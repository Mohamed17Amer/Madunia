import 'package:flutter/material.dart';

import '../../core/l10n/l10n.dart';
import '../../core/l10n/labels.dart';
import '../../core/models/app_user.dart';
import '../../core/models/records.dart';
import '../../core/services/bills_repo.dart';
import '../../core/utils/dates.dart';
import '../../core/widgets/attachments.dart';
import '../../core/widgets/item_actions.dart';
import '../../core/widgets/ui.dart';
import '../common/apt_loader.dart';

/// "I paid" claims waiting for the manager + history.
class PaymentsPage extends StatelessWidget {
  final String aptId;
  const PaymentsPage({super.key, required this.aptId});

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    child: Scaffold(
      appBar: AppBar(
        title: Text(context.t('payments')),
        actions: const [ShotButton()],
        bottom: TabBar(tabs: [
          Tab(text: context.t('waiting')),
          Tab(text: context.t('history')),
        ]),
      ),
      body: AptLoader(
        aptId: aptId,
        requirePerm: AppPerm.receipts,
        builder: (context, d) => TabBarView(
          children: [
            _Claims(data: d, pending: true),
            _Claims(data: d, pending: false),
          ],
        ),
      ),
    ),
  );
}

class _Claims extends StatefulWidget {
  final AptData data;
  final bool pending;
  const _Claims({required this.data, required this.pending});

  @override
  State<_Claims> createState() => _ClaimsState();
}

class _ClaimsState extends State<_Claims> {
  late final _stream = const BillsRepo().watchClaims(widget.data.apt.id, pendingOnly: widget.pending);
  final Set<String> _busy = {};

  Future<void> _review(PaymentClaim c, bool approve) async {
    String note = '';
    if (!approve) {
      final r = await promptText(context, title: context.t('reject_reason'), label: context.t('note_optional'));
      if (r == null) return;
      note = r;
    }
    setState(() => _busy.add(c.id));
    try {
      await const BillsRepo().reviewClaim(
        actor: widget.data.me,
        apartmentId: widget.data.apt.id,
        claim: c,
        approve: approve,
        addIncome: widget.data.apt.autoIncomeOnConfirm,
        note: note,
      );
    } catch (_) {
      if (mounted) showSnack(context, context.t('err_generic'), error: true);
    } finally {
      if (mounted) setState(() => _busy.remove(c.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return StreamView<List<PaymentClaim>>(
      stream: _stream,
      builder: (context, list) {
        final items = widget.pending ? list : list.where((c) => c.status != 'pending').toList();
        if (items.isEmpty) {
          return EmptyState(
            icon: Icons.verified_outlined,
            title: context.t(widget.pending ? 'no_claims' : 'no_history'),
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: items.length,
          separatorBuilder: (_, _) => const Gap(8),
          itemBuilder: (context, i) {
            final c = items[i];
            return Constrained(
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Icon(Labels.methodIcon(c.method), color: cs.primary),
                          const Gap(8),
                          Expanded(
                            child: Text(c.userName, style: const TextStyle(fontWeight: FontWeight.w700)),
                          ),
                          MoneyText(c.amount),
                        ],
                      ),
                      const Gap(4),
                      Text(
                        '${c.itemName} · ${Labels.method(context, c.method)} · ${Dates.relative(c.createdAt, ar: context.isAr)}',
                        style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12.5),
                      ),
                      if (c.reference.isNotEmpty)
                        Text('${context.t('pay_ref')}: ${c.reference}', textDirection: TextDirection.ltr),
                      if (!widget.pending)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: Pill(
                              context.t(c.status == 'approved' ? 'approved' : 'rejected'),
                              color: c.status == 'approved' ? const Color(0xFF2E7D6B) : cs.error,
                            ),
                          ),
                        ),
                      const Gap(10),
                      Row(
                        children: [
                          if (c.attachmentId != null)
                            OutlinedButton.icon(
                              icon: const Icon(Icons.image_rounded),
                              label: Text(context.t('receipt')),
                              onPressed: () => openAttachmentById(context, c.attachmentId!),
                            ),
                          const Spacer(),
                          if (widget.pending) ...[
                            TextButton(
                              onPressed: _busy.contains(c.id) ? null : () => _review(c, false),
                              child: Text(context.t('reject')),
                            ),
                            const Gap(6),
                            FilledButton(
                              onPressed: _busy.contains(c.id) ? null : () => _review(c, true),
                              child: Text(context.t('approve')),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}
