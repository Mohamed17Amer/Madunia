import 'package:flutter/material.dart';

import '../../core/l10n/l10n.dart';
import '../../core/l10n/labels.dart';
import '../../core/models/apartment.dart';
import '../../core/models/app_user.dart';
import '../../core/models/bill_item.dart';
import '../../core/services/attachments_repo.dart';
import '../../core/services/bills_repo.dart';
import '../../core/utils/launch.dart';
import '../../core/utils/money.dart';
import '../../core/utils/pay_bridge.dart';
import '../../core/widgets/attachments.dart';
import '../../core/widgets/item_actions.dart';
import '../../core/widgets/ui.dart';

const _methods = ['instapay', 'wallet', 'cash'];
/// The manager may also record a bank transfer.
const managerPayMethods = ['cash', 'instapay', 'wallet', 'bank'];

/// Resident: pay with InstaPay / wallet / cash, then send "I paid".
/// With [item] = null it pays [total] (everything owed); the manager's
/// confirmation then settles the lines oldest first in one receipt.
Future<void> showPaySheet(
  BuildContext context, {
  BillItem? item,
  double? total,
  required AppUser me,
  required Apartment apt,
}) => showAppSheet<void>(context, _PaySheet(item: item, total: total ?? item?.remaining ?? 0, me: me, apt: apt));

class _PaySheet extends StatefulWidget {
  final BillItem? item;
  final double total;
  final AppUser me;
  final Apartment apt;
  const _PaySheet({required this.item, required this.total, required this.me, required this.apt});

  @override
  State<_PaySheet> createState() => _PaySheetState();
}

class _PaySheetState extends State<_PaySheet> with WidgetsBindingObserver {
  final _form = GlobalKey<FormState>();
  final _shotKey = GlobalKey();
  /// The person left to pay in another app / the dialer.
  bool _away = false;
  bool _back = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _away && mounted) {
      setState(() {
        _away = false;
        _back = true;
      });
    }
  }

  List<String> get _allMethods => [..._methods, for (final e in widget.apt.payment.extras) 'x:${e.id}'];

  String _label(String m) {
    if (m.startsWith('x:')) {
      final e = widget.apt.payment.extras.where((x) => 'x:${x.id}' == m).firstOrNull;
      return e?.label ?? m;
    }
    return Labels.method(context, m);
  }
  late final _amount = TextEditingController(
    text: widget.total.toStringAsFixed(widget.total % 1 == 0 ? 0 : 2),
  );
  final _ref = TextEditingController();
  late String _method = widget.apt.payment.hasInstapay
      ? 'instapay'
      : (widget.apt.payment.hasWallet ? 'wallet' : 'cash');
  PickedFile? _receipt;
  DateTime? _sentAt;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _amount.dispose();
    _ref.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final amount = Money.parse(_amount.text)!;
    if (widget.item != null && amount > widget.total + 0.01) {
      setState(() => _error = context.t('err_amount_more'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final allLabel = context.t('pay_all_label');
    try {
      String? attId;
      if (_receipt != null) {
        attId = await const AttachmentsRepo().upload(
          ownerPath: 'apartments/${widget.apt.id}/receipts/${widget.item?.id ?? 'all_${widget.me.id}'}',
          bytes: _receipt!.bytes,
          name: _receipt!.name,
          mime: _receipt!.mime,
          by: widget.me,
        );
      }
      await const BillsRepo().claimPayment(
        resident: widget.me,
        apartmentId: widget.apt.id,
        item: widget.item,
        amount: amount,
        method: _method.startsWith('x:') ? _label(_method) : _method,
        reference: _ref.text,
        attachmentId: attId,
        managerId: widget.apt.managerId,
        allLabel: allLabel,
      );
      if (!mounted) return;
      // Automatic screenshot of what was sent (amount, method, reference).
      setState(() => _sentAt = DateTime.now());
      await Future<void>.delayed(const Duration(milliseconds: 120));
      final where = await autoShot(_shotKey, 'payment');
      if (!mounted) return;
      final m = ScaffoldMessenger.of(context);
      final text = where == null ? context.t('claim_sent') : '${context.t('claim_sent')} · ${context.t('pay_shot_saved')}';
      Navigator.pop(context);
      m.showSnackBar(SnackBar(content: Text(text)));
    } on FileTooLarge {
      setState(() => _error = context.t('err_file_big'));
    } catch (_) {
      setState(() => _error = context.t('err_generic'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.apt.payment;
    final cs = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: RepaintBoundary(
        key: _shotKey,
        child: Container(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(context.t('pay_title'), style: Theme.of(context).textTheme.titleLarge),
            const Gap(4),
            Text(widget.item?.recordName ?? context.t('pay_all_label'), style: TextStyle(color: cs.onSurfaceVariant)),
            if (_sentAt != null)
              Text(
                '${widget.me.displayName} · ${widget.apt.name} · ${_sentAt!.toString().substring(0, 16)}',
                style: TextStyle(fontSize: 12, color: cs.primary, fontWeight: FontWeight.w700),
              ),
            const Gap(16),
            ChoiceRow<String>(
              values: _allMethods,
              selected: _method,
              label: _label,
              icon: (m) => m.startsWith('x:') ? Icons.payments_outlined : Labels.methodIcon(m),
              onChanged: (m) => setState(() => _method = m),
            ),
            const Gap(12),
            _MethodInfo(
              method: _method,
              info: p,
              amount: () => Money.parse(_amount.text),
              onLeave: () => setState(() => _away = true),
            ),
            if (_back) ...[
              const Gap(10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: cs.tertiaryContainer, borderRadius: BorderRadius.circular(12)),
                child: Text(context.t('pay_back_hint'), style: TextStyle(color: cs.onTertiaryContainer)),
              ),
            ],
            const Gap(16),
            AmountField(controller: _amount, label: context.t('amount')),
            const Gap(12),
            if (_method != 'cash')
              TextFormField(
                controller: _ref,
                decoration: InputDecoration(
                  labelText: context.t('pay_ref'),
                  helperText: context.t('pay_ref_hint'),
                  prefixIcon: const Icon(Icons.tag_rounded),
                ),
              ),
            const Gap(12),
            OutlinedButton.icon(
              icon: Icon(_receipt == null ? Icons.add_photo_alternate_rounded : Icons.check_circle_rounded),
              label: Text(_receipt == null ? context.t('attach_receipt') : _receipt!.name),
              onPressed: () async {
                final f = await pickPhoto(context);
                if (f != null) setState(() => _receipt = f);
              },
            ),
            const Gap(16),
            FormErrorBanner(_error),
            FilledButton(
              onPressed: _busy ? null : _submit,
              child: _busy
                  ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(context.t('i_paid')),
            ),
          ],
        ),
      ),
      ),
      ),
    );
  }
}

class _MethodInfo extends StatelessWidget {
  final String method;
  final PaymentInfo info;
  final double? Function() amount;
  /// Called before leaving the app (other app / dialer) to pay.
  final VoidCallback onLeave;
  const _MethodInfo({required this.method, required this.info, required this.amount, required this.onLeave});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Widget copyRow(String label, String value) => ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(label, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
      subtitle: Text(
        value,
        textDirection: TextDirection.ltr,
        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
      ),
      trailing: IconButton(
        icon: const Icon(Icons.copy_rounded),
        onPressed: () async {
          await Launch.copy(value);
          if (context.mounted) showSnack(context, context.t('copied'));
        },
      ),
    );
    Future<void> go(Future<bool> Function() open, {bool leaves = true}) async {
      if (leaves) onLeave();
      final ok = await open().catchError((_) => false);
      if (!ok && context.mounted) showSnack(context, context.t('cant_open'), error: true);
    }

    Widget linkButtons(String url, {required bool insideFirst}) => Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        FilledButton.tonalIcon(
          icon: Icon(insideFirst ? Icons.web_rounded : Icons.open_in_new_rounded),
          label: Text(context.t(insideFirst ? 'open_inside' : 'open_app')),
          onPressed: () => go(() => Launch.url(url, inside: insideFirst)),
        ),
        OutlinedButton.icon(
          icon: Icon(insideFirst ? Icons.open_in_new_rounded : Icons.web_rounded),
          label: Text(context.t(insideFirst ? 'open_app' : 'open_inside')),
          onPressed: () => go(() => Launch.url(url, inside: !insideFirst)),
        ),
      ],
    );

    Widget dialButton(String template, String number) {
      final code = PaymentInfo.fillUssd(template, number: number, amount: amount());
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilledButton.icon(
            icon: const Icon(Icons.bolt_rounded),
            label: Text(context.t('pay_ussd_direct')),
            onPressed: () => go(() async {
              await PayBridge.ussd(code);
              return true;
            }),
          ),
          Text(code, textAlign: TextAlign.center, textDirection: TextDirection.ltr, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
        ],
      );
    }

    Widget instapayButton() => FilledButton.icon(
      icon: const Icon(Icons.account_balance_rounded),
      label: Text(context.t('open_instapay')),
      onPressed: () => go(() async {
        // the handle is copied first so it can be pasted inside InstaPay
        if (info.instapayHandle.isNotEmpty) await Launch.copy(info.instapayHandle);
        if (context.mounted && info.instapayHandle.isNotEmpty) showSnack(context, context.t('instapay_handle_copied'));
        return PayBridge.openInstapay(link: info.instapayInside ? '' : info.instapayLink);
      }),
    );

    final children = <Widget>[];
    if (method.startsWith('x:')) {
      final e = info.extras.where((x) => 'x:${x.id}' == method).firstOrNull;
      if (e != null) {
        switch (e.kind) {
          case 'link':
            children.add(linkButtons(e.value, insideFirst: e.inside));
          case 'ussd':
            children.add(dialButton(e.value, ''));
          case 'phone':
            children
              ..add(copyRow(e.label, e.value))
              ..add(FilledButton.tonalIcon(
                icon: const Icon(Icons.call_rounded),
                label: Text(context.t('call')),
                onPressed: () => go(() => Launch.call(e.value)),
              ));
          default:
            children.add(copyRow(e.label, e.value));
        }
      }
    } else {
      switch (method) {
        case 'instapay':
          if (!info.hasInstapay) {
            children.add(Text(context.t('no_instapay')));
          } else {
            if (info.instapayHandle.isNotEmpty) {
              children.add(copyRow(context.t('instapay_handle'), info.instapayHandle));
            }
            children.add(instapayButton());
            if (info.instapayLink.isNotEmpty) {
              children.add(OutlinedButton.icon(
                icon: const Icon(Icons.web_rounded),
                label: Text(context.t('open_inside')),
                onPressed: () => go(() => Launch.url(info.instapayLink, inside: true)),
              ));
            }
          }
        case 'wallet':
          if (!info.hasWallet) {
            children.add(Text(context.t('no_wallet')));
          } else {
            children.add(copyRow(
              info.walletName.isEmpty ? context.t('wallet_number') : info.walletName,
              info.walletNumber,
            ));
            final code = info.walletUssd.isNotEmpty ? info.walletUssd : PaymentInfo.guessUssd(info.walletName);
            if (code.isNotEmpty) {
              children.add(dialButton(code, info.walletNumber));
            } else {
              children.add(Text(context.t('wallet_no_code'), style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)));
            }
          }
        default:
          children.add(Text(info.cashNote.isEmpty ? context.t('cash_default') : info.cashNote));
      }
    }
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cs.secondaryContainer.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 8, children: children),
    );
  }
}

/// Manager: record a payment directly (cash in hand, or confirmed transfer).
Future<void> showRecordPaymentSheet(
  BuildContext context, {
  required BillItem item,
  required AppUser me,
  required Apartment apt,
  String residentName = '',
}) => showAppSheet<void>(
  context,
  _RecordPaymentSheet(item: item, me: me, apt: apt, residentName: residentName),
);

class _RecordPaymentSheet extends StatefulWidget {
  final BillItem item;
  final AppUser me;
  final Apartment apt;
  final String residentName;
  const _RecordPaymentSheet({
    required this.item,
    required this.me,
    required this.apt,
    required this.residentName,
  });

  @override
  State<_RecordPaymentSheet> createState() => _RecordPaymentSheetState();
}

class _RecordPaymentSheetState extends State<_RecordPaymentSheet> {
  final _form = GlobalKey<FormState>();
  late final _amount = TextEditingController(
    text: widget.item.remaining.toStringAsFixed(widget.item.remaining % 1 == 0 ? 0 : 2),
  );
  String _method = 'cash';
  late bool _income = widget.apt.autoIncomeOnConfirm;
  bool _busy = false;
  final _shotKey = GlobalKey();
  DateTime? _doneAt;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: RepaintBoundary(
        key: _shotKey,
        child: Container(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(context.t('record_payment'), style: Theme.of(context).textTheme.titleLarge),
            const Gap(4),
            Text('${widget.residentName} · ${widget.item.recordName}'),
            if (_doneAt != null)
              Text('${widget.me.displayName} · ${widget.apt.name} · ${_doneAt!.toString().substring(0, 16)}',
                  style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w700)),
            const Gap(16),
            AmountField(controller: _amount, label: context.t('amount')),
            const Gap(12),
            ChoiceRow<String>(
              values: managerPayMethods,
              selected: _method,
              label: (m) => Labels.method(context, m),
              icon: Labels.methodIcon,
              onChanged: (m) => setState(() => _method = m),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _income,
              onChanged: (v) => setState(() => _income = v),
              title: Text(context.t('add_as_income')),
            ),
            const Gap(8),
            FilledButton(
              onPressed: _busy
                  ? null
                  : () async {
                      if (!_form.currentState!.validate()) return;
                      setState(() => _busy = true);
                      await const BillsRepo().recordPayment(
                        actor: widget.me,
                        item: widget.item,
                        amount: Money.parse(_amount.text)!,
                        method: _method,
                        apartmentIdForLedger: widget.apt.id,
                        addIncome: _income,
                        residentName: widget.residentName,
                      );
                      if (!context.mounted) return;
                      setState(() => _doneAt = DateTime.now());
                      await Future<void>.delayed(const Duration(milliseconds: 120));
                      final where = await autoShot(_shotKey, 'payment');
                      if (!context.mounted) return;
                      final m = ScaffoldMessenger.of(context);
                      final text = where == null ? context.t('saved') : '${context.t('saved')} · ${context.t('pay_shot_saved')}';
                      Navigator.pop(context);
                      m.showSnackBar(SnackBar(content: Text(text)));
                    },
              child: Text(context.t('confirm_payment')),
            ),
          ],
        ),
      ),
      ),
      ),
    );
  }
}
