import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/firebase/refs.dart';
import '../../core/l10n/l10n.dart';
import '../../core/l10n/labels.dart';
import '../../core/models/apartment.dart';
import '../../core/models/app_user.dart';
import '../../core/models/bill_item.dart';
import '../../core/models/inquiry.dart';
import '../../core/services/bills_repo.dart';
import '../../core/utils/dates.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/attachments.dart';
import '../../core/widgets/ui.dart';
import '../inquiries/inquiry_pages.dart';
import 'bill_tile.dart';
import 'pay_sheet.dart';

/// Details of one bill line + the actions allowed for the viewer.
Future<void> showBillSheet(
  BuildContext context, {
  required BillItem item,
  required AppUser me,
  required Apartment apt,
  required bool canManage,
  bool credit = false,
  String residentName = '',
}) {
  return showAppSheet<void>(
    context,
    _BillSheet(
      parent: context,
      item: item,
      me: me,
      apt: apt,
      canManage: canManage,
      credit: credit,
      residentName: residentName,
    ),
  );
}

class _BillSheet extends StatelessWidget {
  final BuildContext parent;
  final BillItem item;
  final AppUser me;
  final Apartment apt;
  final bool canManage;
  final bool credit;
  final String residentName;
  const _BillSheet({
    required this.parent,
    required this.item,
    required this.me,
    required this.apt,
    required this.canManage,
    required this.credit,
    required this.residentName,
  });

  static const _repo = BillsRepo();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isMine = item.userId == me.id;
    final docRef = (credit ? Refs.ownedCol(item.userId) : Refs.debitCol(item.userId)).doc(item.id);
    final ownerPath = docRef.path;

    Widget row(String k, String v) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          SizedBox(
            width: 120,
            child: Text(k, style: TextStyle(color: cs.onSurfaceVariant)),
          ),
          Expanded(child: Text(v, style: const TextStyle(fontWeight: FontWeight.w600))),
        ],
      ),
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Labels.categoryIcon(item.category), color: cs.primary),
              const Gap(8),
              Expanded(
                child: Text(
                  item.recordName,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
              BillStatusPill(item, credit: credit),
            ],
          ),
          const Gap(12),
          Center(
            child: MoneyText(
              item.recordMoneyValue,
              style: Theme.of(context).textTheme.headlineMedium,
            ),
          ),
          if (!credit && item.paidAmount > 0)
            Center(
              child: Text(
                '${context.t('paid_so_far')}: ${Money.format(item.paidAmount)} · ${context.t('remaining')}: ${Money.format(item.remaining)}',
                style: TextStyle(color: cs.onSurfaceVariant),
              ),
            ),
          const Gap(12),
          if (residentName.isNotEmpty) row(context.t('resident'), residentName),
          row(context.t('category'), Labels.category(context, item.category)),
          if (item.dueDate != null) row(context.t('due_date'), Dates.day(item.dueDate)),
          row(context.t('created_at'), Dates.dayTime(item.createdAt)),
          if (item.createdByName.isNotEmpty) row(context.t('added_by'), item.createdByName),
          if (item.paidAt != null) row(context.t('paid_at'), Dates.dayTime(item.paidAt)),
          if (item.paymentMethod.isNotEmpty)
            row(context.t('pay_method'), Labels.method(context, item.paymentMethod)),
          if (item.note.isNotEmpty) row(context.t('note'), item.note),
          const Gap(12),
          Text(context.t('files'), style: const TextStyle(fontWeight: FontWeight.w700)),
          const Gap(8),
          AttachmentStrip(
            ownerPath: ownerPath,
            ownerDoc: docRef,
            actor: me,
            canAdd: canManage || isMine,
            canDelete: canManage,
          ),
          const Gap(20),
          // ---------------- resident actions ----------------
          if (isMine && !credit && item.isOwed && !item.isClaimed)
            FilledButton.icon(
              icon: const Icon(Icons.payments_rounded),
              label: Text(context.t('pay_now')),
              onPressed: () {
                Navigator.pop(context);
                showPaySheet(parent, item: item, me: me, apt: apt);
              },
            ),
          if (isMine)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: OutlinedButton.icon(
                icon: const Icon(Icons.help_outline_rounded),
                label: Text(context.t('iq_about_item')),
                onPressed: () {
                  Navigator.pop(context);
                  showNewInquirySheet(
                    parent,
                    aptId: apt.id,
                    me: me,
                    managerId: apt.managerId,
                    topic: InquiryTopic.bill,
                    refId: item.id,
                    refTitle: item.recordName,
                  );
                },
              ),
            ),
          if (isMine && item.isClaimed)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                context.t('claim_waiting'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xFFD28A1E), fontWeight: FontWeight.w600),
              ),
            ),
          // ---------------- manager actions ----------------
          if (canManage) ...[
            if (!credit && item.isOwed)
              FilledButton.icon(
                icon: const Icon(Icons.task_alt_rounded),
                label: Text(context.t('record_payment')),
                onPressed: () {
                  Navigator.pop(context);
                  showRecordPaymentSheet(
                    parent,
                    item: item,
                    me: me,
                    apt: apt,
                    residentName: residentName,
                  );
                },
              ),
            if (credit && !item.isPaid)
              FilledButton.icon(
                icon: const Icon(Icons.task_alt_rounded),
                label: Text(context.t('mark_settled')),
                onPressed: () async {
                  Navigator.pop(context);
                  await _repo.update(
                    actor: me,
                    item: item,
                    credit: true,
                    fields: {'status': ItemStatus.paid, 'paidAt': DateTime.now()},
                  );
                },
              ),
            const Gap(8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.edit_rounded),
                    label: Text(context.t('edit')),
                    onPressed: () {
                      Navigator.pop(context);
                      parent.push(
                        '/apt/${apt.id}/bill/edit',
                        extra: BillEditArgs(item: item, credit: credit),
                      );
                    },
                  ),
                ),
                const Gap(8),
                if (item.isPaid || item.isCancelled)
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.undo_rounded),
                      label: Text(context.t('reopen')),
                      onPressed: () async {
                        Navigator.pop(context);
                        if (credit) {
                          await _repo.update(
                            actor: me,
                            item: item,
                            credit: true,
                            fields: {'status': ItemStatus.pending},
                          );
                        } else {
                          await _repo.reopen(me, item);
                        }
                      },
                    ),
                  )
                else
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.block_rounded),
                      label: Text(context.t('cancel_item')),
                      onPressed: () async {
                        Navigator.pop(context);
                        await _repo.update(
                          actor: me,
                          item: item,
                          credit: credit,
                          fields: {'status': ItemStatus.cancelled},
                        );
                      },
                    ),
                  ),
              ],
            ),
            const Gap(8),
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: cs.error),
              icon: const Icon(Icons.delete_outline_rounded),
              label: Text(context.t('delete')),
              onPressed: () async {
                final ok = await confirm(
                  context,
                  title: context.t('delete_item_q'),
                  message: item.recordName,
                  danger: true,
                  okText: context.t('delete'),
                );
                if (!ok || !context.mounted) return;
                Navigator.pop(context);
                await _repo.delete(actor: me, item: item, credit: credit);
              },
            ),
          ],
        ],
      ),
    );
  }
}

/// Route extra for the bill editor in edit mode.
class BillEditArgs {
  final BillItem item;
  final bool credit;
  const BillEditArgs({required this.item, this.credit = false});
}
