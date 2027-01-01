import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n/l10n.dart';
import '../../core/l10n/labels.dart';
import '../../core/models/app_user.dart';
import '../../core/models/bill_item.dart';
import '../../core/models/receipt.dart';
import '../../core/router/nav.dart';
import '../../core/services/attachments_repo.dart';
import '../../core/services/places_repo.dart';
import '../../core/services/receipts_repo.dart';
import '../../core/utils/dates.dart';
import '../../core/utils/launch.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/attachments.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/celebration.dart';
import '../../core/widgets/item_actions.dart';
import '../../core/widgets/ui.dart';
import '../bills/pay_sheet.dart';
import '../common/apt_loader.dart';

const _repo = ReceiptsRepo();

/// Manager: receive money from a resident (ERP style). One amount settles the
/// selected lines oldest first; anything extra becomes a credit for them.
Future<void> showCollectSheet(BuildContext context, AptData d, {AppUser? resident}) =>
    showAppSheet<void>(context, _Collect(parent: context, data: d, preset: resident));

class _Collect extends StatefulWidget {
  final BuildContext parent;
  final AptData data;
  final AppUser? preset;
  const _Collect({required this.parent, required this.data, this.preset});

  @override
  State<_Collect> createState() => _CollectState();
}

class _CollectState extends State<_Collect> {
  late AppUser? _who = widget.preset;
  Future<List<BillItem>>? _lines;
  final Set<String> _picked = {};
  final _amount = TextEditingController();
  final _ref = TextEditingController();
  final _note = TextEditingController();
  String _method = 'cash';
  late bool _income = widget.data.apt.autoIncomeOnConfirm;
  PickedFile? _file;
  bool _busy = false;
  String? _error;
  bool _amountTouched = false;

  @override
  void initState() {
    super.initState();
    if (_who != null) _load(_who!);
  }

  @override
  void dispose() {
    _amount.dispose();
    _ref.dispose();
    _note.dispose();
    super.dispose();
  }

  void _load(AppUser u) {
    setState(() {
      _who = u;
      _picked.clear();
      _amountTouched = false;
      _lines = _repo.openLines(u.id).then((l) {
        if (mounted) {
          setState(() {
            _picked.addAll(l.map((e) => e.id));
            _syncAmount(l);
          });
        }
        return l;
      });
    });
  }

  void _syncAmount(List<BillItem> lines) {
    if (_amountTouched) return;
    final sum = lines.where((e) => _picked.contains(e.id)).fold<double>(0, (s, e) => s + e.remaining);
    _amount.text = sum.toStringAsFixed(sum % 1 == 0 ? 0 : 2);
  }

  Future<void> _submit(List<BillItem> lines) async {
    final who = _who;
    final amount = Money.parse(_amount.text);
    if (who == null || amount == null || amount <= 0) {
      setState(() => _error = context.t('v_amount'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      String? att;
      if (_file != null) {
        att = await const AttachmentsRepo().upload(
          ownerPath: 'apartments/${widget.data.apt.id}/receipts/collect_${who.id}',
          bytes: _file!.bytes,
          name: _file!.name,
          mime: _file!.mime,
          by: widget.data.me,
        );
      }
      final ordered = [for (final l in lines) if (_picked.contains(l.id)) l.id];
      final id = await _repo.collect(
        actor: widget.data.me,
        apartmentId: widget.data.apt.id,
        residentId: who.id,
        residentName: who.displayName,
        amount: amount,
        method: _method,
        itemIds: ordered,
        reference: _ref.text,
        note: _note.text,
        attachmentId: att,
        addIncome: _income,
      );
      if (!mounted) return;
      final p = widget.parent;
      Navigator.pop(context);
      if (p.mounted) {
        celebrate(p, p.t('receipt_done'), icon: Icons.verified_rounded);
        p.push('/apt/${widget.data.apt.id}/receipt/$id');
      }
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
    final d = widget.data;
    final cs = Theme.of(context).colorScheme;
    final people = d.residents.where((r) => r.active && (r.livesHere || r.netDue > 0.009)).toList()
      ..sort((a, b) => b.netDue.compareTo(a.netDue));
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(context.t('collect'), style: Theme.of(context).textTheme.titleLarge),
          const Gap(10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final r in people)
                ChoiceChip(
                  selected: _who?.id == r.id,
                  label: Text('${r.displayName} · ${Money.format(r.netDue > 0 ? r.netDue : 0)}'),
                  onSelected: (_) => _load(r),
                ),
            ],
          ),
          const Gap(12),
          if (_who == null)
            Text(context.t('collect_pick'), style: TextStyle(color: cs.onSurfaceVariant))
          else
            FutureBuilder<List<BillItem>>(
              future: _lines,
              builder: (context, snap) {
                if (!snap.hasData) return const LoadingView();
                final lines = snap.data!;
                final amount = Money.parse(_amount.text) ?? 0;
                final preview = allocatePayment(amount, [
                  for (final l in lines)
                    if (_picked.contains(l.id)) (id: l.id, name: l.recordName, remaining: l.remaining),
                ]);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (lines.isEmpty)
                      Text(context.t('collect_no_open'), style: TextStyle(color: cs.onSurfaceVariant))
                    else ...[
                      Text(context.t('collect_lines'), style: const TextStyle(fontWeight: FontWeight.w700)),
                      for (final l in lines)
                        CheckboxListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          value: _picked.contains(l.id),
                          onChanged: (v) => setState(() {
                            v == true ? _picked.add(l.id) : _picked.remove(l.id);
                            _syncAmount(lines);
                          }),
                          title: Text(l.recordName),
                          subtitle: Text([
                            Labels.category(context, l.category),
                            if (l.dueDate != null) Dates.day(l.dueDate),
                          ].join(' · ')),
                          secondary: MoneyText(l.remaining),
                        ),
                    ],
                    const Gap(10),
                    AmountField(
                      controller: _amount,
                      label: context.t('amount'),
                      onChanged: (_) => setState(() => _amountTouched = true),
                    ),
                    const Gap(8),
                    if (amount > 0)
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: cs.secondaryContainer.withValues(alpha: 0.5),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(context.t('collect_preview'), style: const TextStyle(fontWeight: FontWeight.w700)),
                            for (final a in preview.lines) Text('• ${a.name}: ${Money.format(a.amount)}'),
                            if (preview.leftover > 0.009)
                              Text('• ${context.t('collect_credit')}: ${Money.format(preview.leftover)}',
                                  style: const TextStyle(color: Color(0xFF2E7D6B), fontWeight: FontWeight.w700)),
                          ],
                        ),
                      ),
                    const Gap(12),
                    ChoiceRow<String>(
                      values: managerPayMethods,
                      selected: _method,
                      label: (m) => Labels.method(context, m),
                      icon: Labels.methodIcon,
                      onChanged: (m) => setState(() => _method = m),
                    ),
                    const Gap(10),
                    if (_method != 'cash')
                      TextField(
                        controller: _ref,
                        decoration: InputDecoration(labelText: context.t('pay_ref'), prefixIcon: const Icon(Icons.tag_rounded)),
                      ),
                    const Gap(8),
                    TextField(controller: _note, decoration: InputDecoration(labelText: context.t('note'))),
                    const Gap(8),
                    OutlinedButton.icon(
                      icon: Icon(_file == null ? Icons.attach_file_rounded : Icons.check_circle_rounded),
                      label: Text(_file == null ? context.t('attach_receipt') : _file!.name),
                      onPressed: () async {
                        final f = await pickPhoto(context);
                        if (f != null) setState(() => _file = f);
                      },
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _income,
                      onChanged: (v) => setState(() => _income = v),
                      title: Text(context.t('add_as_income')),
                    ),
                    FormErrorBanner(_error),
                    FilledButton.icon(
                      icon: const Icon(Icons.receipt_rounded),
                      label: Text(context.t('collect_save')),
                      onPressed: _busy ? null : () => _submit(lines),
                    ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }
}

/// Receipts list with totals per method (like a cash drawer).
class ReceiptsPage extends StatelessWidget {
  final String aptId;
  const ReceiptsPage({super.key, required this.aptId});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.t('receipts')), actions: const [ShotButton(name: 'receipts')]),
    body: AptLoader(aptId: aptId, builder: (context, d) => _Receipts(data: d)),
  );
}

class _Receipts extends StatefulWidget {
  final AptData data;
  const _Receipts({required this.data});

  @override
  State<_Receipts> createState() => _ReceiptsState();
}

class _ReceiptsState extends State<_Receipts> {
  late final _stream = _repo.watch(
    widget.data.apt.id,
    userId: widget.data.can(AppPerm.receipts) ? null : widget.data.me.id,
  );
  DateTime? _month = DateTime(DateTime.now().year, DateTime.now().month);

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      floatingActionButton: d.can(AppPerm.receipts)
          ? FloatingActionButton.extended(
              heroTag: 'collect',
              icon: const Icon(Icons.add_card_rounded),
              label: Text(context.t('collect')),
              onPressed: () => showCollectSheet(context, d),
            )
          : null,
      body: StreamView<List<Receipt>>(
        stream: _stream,
        builder: (context, all) {
          final months = {for (final r in all) if (r.createdAt != null) Dates.ym(r.createdAt!)}.toList()
            ..sort((a, b) => b.compareTo(a));
          final shown = _month == null
              ? all
              : all.where((r) => r.createdAt != null && Dates.sameMonth(r.createdAt!, _month!)).toList();
          final valid = shown.where((r) => !r.voided);
          final byMethod = <String, double>{};
          for (final r in valid) {
            byMethod[r.method] = (byMethod[r.method] ?? 0) + r.amount;
          }
          final total = valid.fold<double>(0, (s, r) => s + r.amount);
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              Constrained(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      height: 44,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          Padding(
                            padding: const EdgeInsetsDirectional.only(end: 6),
                            child: ChoiceChip(
                              label: Text(context.t('all_time')),
                              selected: _month == null,
                              onSelected: (_) => setState(() => _month = null),
                            ),
                          ),
                          for (final m in {Dates.ym(DateTime.now()), ...months})
                            Padding(
                              padding: const EdgeInsetsDirectional.only(end: 6),
                              child: ChoiceChip(
                                label: Text(Dates.monthLabel(Dates.parseYm(m)!, ar: context.isAr)),
                                selected: _month != null && Dates.ym(_month!) == m,
                                onSelected: (_) => setState(() => _month = Dates.parseYm(m)),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const Gap(8),
                    StatGrid(children: [
                      StatTile(
                        label: context.t('receipts_total'),
                        value: Money.format(total),
                        icon: Icons.account_balance_wallet_rounded,
                        color: const Color(0xFF2E7D6B),
                      ),
                      for (final e in byMethod.entries)
                        StatTile(
                          label: Labels.method(context, e.key),
                          value: Money.format(e.value),
                          icon: Labels.methodIcon(e.key),
                        ),
                    ]),
                    const Gap(10),
                    if (shown.isEmpty)
                      EmptyState(icon: Icons.receipt_outlined, title: context.t('receipts_none')),
                    for (final r in shown)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: ItemActions(
                          shotName: r.code,
                          copyText: () => receiptText(context, r, d),
                          child: Card(
                            child: ListTile(
                              leading: CircleAvatar(child: Icon(Labels.methodIcon(r.method), size: 20)),
                              title: Text(
                                '${r.code} · ${receiptName(d, r.userId, r.userName)}',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  decoration: r.voided ? TextDecoration.lineThrough : null,
                                ),
                              ),
                              subtitle: Text([
                                Labels.method(context, r.method),
                                Dates.dayTime(r.createdAt),
                                if (r.voided) context.t('receipt_voided'),
                              ].join(' · ')),
                              trailing: MoneyText(
                                r.amount,
                                style: TextStyle(color: r.voided ? cs.outline : const Color(0xFF2E7D6B)),
                              ),
                              onTap: () => context.open('/apt/${d.apt.id}/receipt/${r.id}'),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Name of a person on a receipt: the display name, or the login username
/// when the apartment (or the voucher toggle) says so.
String receiptName(AptData d, String userId, String fallback, {bool? username}) {
  final u = d.residentById(userId);
  if (u == null) return fallback;
  return (username ?? d.apt.receiptShowsUsername) && u.uniqueName.isNotEmpty ? u.uniqueName : u.displayName;
}

String receiptText(BuildContext context, Receipt r, AptData d, {bool? username}) => [
  '${context.t('receipt_voucher')} ${r.code}${r.voided ? ' (${context.t('receipt_voided')})' : ''}',
  '${d.apt.name} · ${Dates.dayTime(r.createdAt)}',
  '${context.t('receipt_from')}: ${receiptName(d, r.userId, r.userName, username: username)}',
  '${context.t('amount')}: ${Money.format(r.amount)} · ${Labels.method(context, r.method)}',
  if (r.reference.isNotEmpty) '${context.t('pay_ref')}: ${r.reference}',
  for (final l in r.lines) '• ${l.name}: ${Money.format(l.amount)}',
  if (r.creditAdded > 0.009) '• ${context.t('collect_credit')}: ${Money.format(r.creditAdded)}',
  if (r.note.isNotEmpty) r.note,
  '${context.t('receipt_by')}: ${receiptName(d, r.createdById, r.createdByName, username: username)}',
  '',
  '— ${Brand.footer}',
].join('\n');

/// One receipt as a voucher, ready to screenshot / share / void.
class ReceiptPage extends StatelessWidget {
  final String aptId;
  final String receiptId;
  const ReceiptPage({super.key, required this.aptId, required this.receiptId});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.t('receipt_voucher')), actions: const [ShotButton(name: 'receipt')]),
    body: AptLoader(
      aptId: aptId,
      builder: (context, d) => StreamBuilder<Receipt?>(
        stream: _repo.watchOne(aptId, receiptId),
        builder: (context, snap) {
          if (!snap.hasData && snap.connectionState == ConnectionState.waiting) return const LoadingView();
          final r = snap.data;
          if (r == null) return EmptyState(icon: Icons.search_off_rounded, title: context.t('not_found'));
          if (!d.can(AppPerm.receipts) && r.userId != d.me.id) {
            return EmptyState(icon: Icons.lock_rounded, title: context.t('no_access'));
          }
          return _Voucher(data: d, r: r);
        },
      ),
    ),
  );
}

class _Voucher extends StatefulWidget {
  final AptData data;
  final Receipt r;
  const _Voucher({required this.data, required this.r});

  @override
  State<_Voucher> createState() => _VoucherState();
}

class _VoucherState extends State<_Voucher> {
  AptData get data => widget.data;
  Receipt get r => widget.r;
  late bool _username = widget.data.apt.receiptShowsUsername;

  Future<void> _setNameMode(bool username) async {
    setState(() => _username = username);
    // The manager's choice becomes the apartment's default for all receipts.
    if (!data.canManage) return;
    try {
      await const PlacesRepo().updateApartment(data.apt.id, data.me, {'receiptShowsUsername': username});
    } catch (_) {}
  }

  Future<void> _void(BuildContext context) async {
    final reason = await promptText(context, title: context.t('receipt_void_q'), label: context.t('receipt_void_reason'));
    if (reason == null || reason.trim().isEmpty || !context.mounted) return;
    try {
      await _repo.voidReceipt(actor: data.me, apartmentId: data.apt.id, r: r, reason: reason);
      if (context.mounted) showSnack(context, context.t('receipt_voided'));
    } catch (_) {
      if (context.mounted) showSnack(context, context.t('err_generic'), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final resident = data.residentById(r.userId);
    Widget row(String k, String v) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(width: 110, child: Text(k, style: TextStyle(color: cs.onSurfaceVariant))),
          Expanded(child: Text(v, style: const TextStyle(fontWeight: FontWeight.w600))),
        ],
      ),
    );
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Constrained(
          maxWidth: 560,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SegmentedButton<bool>(
                segments: [
                  ButtonSegment(value: false, icon: const Icon(Icons.badge_rounded), label: Text(context.t('receipt_name_display'))),
                  ButtonSegment(value: true, icon: const Icon(Icons.alternate_email_rounded), label: Text(context.t('receipt_name_username'))),
                ],
                selected: {_username},
                onSelectionChanged: (v) => _setNameMode(v.first),
              ),
              const Gap(8),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const AmBrandMark(size: 36),
                          const Gap(10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(context.t('receipt_voucher'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
                                Text(data.apt.name, style: TextStyle(color: cs.onSurfaceVariant)),
                              ],
                            ),
                          ),
                          Text(r.code, textDirection: TextDirection.ltr, style: const TextStyle(fontWeight: FontWeight.w800)),
                        ],
                      ),
                      if (r.voided)
                        Container(
                          margin: const EdgeInsets.only(top: 10),
                          padding: const EdgeInsets.all(8),
                          color: cs.errorContainer,
                          child: Text('${context.t('receipt_voided')}: ${r.voidReason}'),
                        ),
                      const Divider(height: 24),
                      Center(
                        child: MoneyText(
                          r.amount,
                          style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                            color: r.voided ? cs.outline : const Color(0xFF2E7D6B),
                          ),
                        ),
                      ),
                      const Gap(10),
                      row(context.t('receipt_from'), receiptName(data, r.userId, r.userName, username: _username)),
                      row(context.t('pay_method'), Labels.method(context, r.method)),
                      if (r.reference.isNotEmpty) row(context.t('pay_ref'), r.reference),
                      row(context.t('date'), Dates.dayTime(r.createdAt)),
                      row(context.t('receipt_by'), receiptName(data, r.createdById, r.createdByName, username: _username)),
                      if (r.note.isNotEmpty) row(context.t('note'), r.note),
                      const Divider(height: 20),
                      Text(context.t('receipt_lines'), style: const TextStyle(fontWeight: FontWeight.w700)),
                      for (final l in r.lines)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: Row(
                            children: [
                              Expanded(child: Text(l.name)),
                              MoneyText(l.amount),
                            ],
                          ),
                        ),
                      if (r.creditAdded > 0.009)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Row(
                            children: [
                              Expanded(child: Text(context.t('collect_credit'))),
                              MoneyText(r.creditAdded, style: const TextStyle(color: Color(0xFF2E7D6B))),
                            ],
                          ),
                        ),
                      const Gap(14),
                      const Center(child: PoweredBy()),
                    ],
                  ),
                ),
              ),
              if (r.attachmentId != null) ...[
                const Gap(8),
                OutlinedButton.icon(
                  icon: const Icon(Icons.image_rounded),
                  label: Text(context.t('view_receipt')),
                  onPressed: () => openAttachmentById(context, r.attachmentId!),
                ),
              ],
              const Gap(12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.copy_rounded),
                      label: Text(context.t('copy')),
                      onPressed: () async {
                        await Launch.copy(receiptText(context, r, data, username: _username));
                        if (context.mounted) showSnack(context, context.t('copied'));
                      },
                    ),
                  ),
                  const Gap(8),
                  Expanded(
                    child: FilledButton.icon(
                      icon: const Icon(Icons.chat_rounded),
                      label: Text(context.t('send_whatsapp')),
                      onPressed: () {
                        final text = receiptText(context, r, data, username: _username);
                        final phone = resident == null
                            ? ''
                            : (resident.whatsapp.isNotEmpty ? resident.whatsapp : resident.phoneNumber);
                        if (data.can(AppPerm.receipts) && phone.isNotEmpty) {
                          Launch.whatsapp(phone, text);
                        } else {
                          Launch.whatsappShare(text);
                        }
                      },
                    ),
                  ),
                ],
              ),
              if (data.can(AppPerm.receipts) && !r.voided) ...[
                const Gap(8),
                TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: cs.error),
                  icon: const Icon(Icons.block_rounded),
                  label: Text(context.t('receipt_void')),
                  onPressed: () => _void(context),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
