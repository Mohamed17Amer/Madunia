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
import '../../core/widgets/attachments.dart';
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

class _PaySheetState extends State<_PaySheet> {
  final _form = GlobalKey<FormState>();
  late final _amount = TextEditingController(
    text: widget.total.toStringAsFixed(widget.total % 1 == 0 ? 0 : 2),
  );
  final _ref = TextEditingController();
  late String _method = widget.apt.payment.hasInstapay
      ? 'instapay'
      : (widget.apt.payment.hasWallet ? 'wallet' : 'cash');
  PickedFile? _receipt;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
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
        method: _method,
        reference: _ref.text,
        attachmentId: attId,
        managerId: widget.apt.managerId,
        allLabel: allLabel,
      );
      if (!mounted) return;
      final m = ScaffoldMessenger.of(context);
      final text = context.t('claim_sent');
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
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(context.t('pay_title'), style: Theme.of(context).textTheme.titleLarge),
            const Gap(4),
            Text(widget.item?.recordName ?? context.t('pay_all_label'), style: TextStyle(color: cs.onSurfaceVariant)),
            const Gap(16),
            ChoiceRow<String>(
              values: _methods,
              selected: _method,
              label: (m) => Labels.method(context, m),
              icon: Labels.methodIcon,
              onChanged: (m) => setState(() => _method = m),
            ),
            const Gap(12),
            _MethodInfo(method: _method, info: p),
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
    );
  }
}

class _MethodInfo extends StatelessWidget {
  final String method;
  final PaymentInfo info;
  const _MethodInfo({required this.method, required this.info});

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

    final children = <Widget>[];
    switch (method) {
      case 'instapay':
        if (!info.hasInstapay) {
          children.add(Text(context.t('no_instapay')));
        } else {
          if (info.instapayHandle.isNotEmpty) {
            children.add(copyRow(context.t('instapay_handle'), info.instapayHandle));
          }
          if (info.instapayLink.isNotEmpty) {
            children.add(FilledButton.tonalIcon(
              icon: const Icon(Icons.open_in_new_rounded),
              label: Text(context.t('open_instapay')),
              onPressed: () => Launch.url(info.instapayLink),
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
        }
      default:
        children.add(Text(info.cashNote.isEmpty ? context.t('cash_default') : info.cashNote));
    }
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cs.secondaryContainer.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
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

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(context.t('record_payment'), style: Theme.of(context).textTheme.titleLarge),
            const Gap(4),
            Text('${widget.residentName} · ${widget.item.recordName}'),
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
                      final m = ScaffoldMessenger.of(context);
                      final text = context.t('saved');
                      Navigator.pop(context);
                      m.showSnackBar(SnackBar(content: Text(text)));
                    },
              child: Text(context.t('confirm_payment')),
            ),
          ],
        ),
      ),
    );
  }
}
