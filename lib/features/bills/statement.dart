import 'package:flutter/material.dart';

import '../../core/io/table_export.dart';
import '../../core/l10n/l10n.dart';
import '../../core/l10n/labels.dart';
import '../../core/models/app_user.dart';
import '../../core/models/bill_item.dart';
import '../../core/services/bills_repo.dart';
import '../../core/utils/dates.dart';
import '../../core/utils/launch.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/ui.dart';

/// Plain-text account statement ("كشف حساب") for one resident:
/// every unpaid line, credits, and the net amount. Shared by copy or WhatsApp.
String buildStatementText(
  BuildContext context, {
  required AppUser resident,
  required String apartmentName,
  required List<BillItem> debit,
  required List<BillItem> credit,
}) {
  final open = debit.where((e) => e.remaining > 0.009).toList()
    ..sort((a, b) => a.sortDate.compareTo(b.sortDate));
  final credits = credit.where((e) => !e.isPaid && !e.isCancelled).toList();
  final owed = open.fold<double>(0, (s, e) => s + e.remaining);
  final cr = credits.fold<double>(0, (s, e) => s + (e.recordMoneyValue - e.paidAmount));
  final net = owed - cr;

  final lines = <String>[
    '${context.t('statement')} — ${resident.displayName}',
    '$apartmentName · ${Dates.day(DateTime.now())}',
    '',
  ];
  if (open.isEmpty) {
    lines.add(context.t('statement_nothing_open'));
  } else {
    lines.add('${context.t('statement_open_items')}:');
    for (final e in open) {
      final part = e.paidAmount > 0.009
          ? ' (${context.t('paid_part')} ${Money.format(e.paidAmount)})'
          : '';
      final due = e.dueDate == null ? '' : ' · ${context.t('due')} ${Dates.day(e.dueDate)}';
      lines.add('• ${Labels.category(context, e.category)}: ${e.recordName} = '
          '${Money.format(e.remaining)}$part$due');
    }
  }
  if (credits.isNotEmpty) {
    lines
      ..add('')
      ..add('${context.t('credits')}:');
    for (final e in credits) {
      lines.add('• ${e.recordName} = ${Money.format(e.recordMoneyValue - e.paidAmount)}');
    }
  }
  lines
    ..add('')
    ..add('${context.t('owed_total')}: ${Money.format(owed)}')
    ..add('${context.t('credits')}: ${Money.format(cr)}')
    ..add('${context.t('statement_net')}: ${Money.format(net > 0 ? net : 0)}');
  if (net < -0.009) {
    lines.add('${context.t('statement_balance_for_you')}: ${Money.format(-net)}');
  }
  lines
    ..add('')
    ..add('— ${Brand.footer}');
  return lines.join('\n');
}

/// The same statement as a table for PDF / Excel / Word / CSV / text.
ExportTable buildStatementTable(
  BuildContext context, {
  required AppUser resident,
  required String apartmentName,
  required List<BillItem> debit,
  required List<BillItem> credit,
}) {
  final all = [...debit]..sort((a, b) => a.sortDate.compareTo(b.sortDate));
  final owed = debit.where((e) => e.remaining > 0.009).fold<double>(0, (s, e) => s + e.remaining);
  final cr = credit.where((e) => !e.isPaid && !e.isCancelled).fold<double>(0, (s, e) => s + (e.recordMoneyValue - e.paidAmount));
  return ExportTable(
    title: '${context.t('statement')} — ${resident.displayName} — $apartmentName',
    headers: [
      context.t('imp_date'),
      context.t('category'),
      context.t('imp_item'),
      context.t('amount'),
      context.t('paid_part'),
      context.t('remaining'),
      context.t('status'),
    ],
    rows: [
      for (final e in all)
        [
          Dates.day(e.dueDate ?? e.createdAt),
          Labels.category(context, e.category),
          e.recordName,
          Money.format(e.recordMoneyValue, withCurrency: false),
          Money.format(e.paidAmount, withCurrency: false),
          Money.format(e.remaining, withCurrency: false),
          context.t(e.isPaid ? 'f_paid' : (e.isCancelled ? 'cancelled' : 'f_due')),
        ],
      for (final e in credit.where((e) => !e.isCancelled))
        [Dates.day(e.createdAt), context.t('credits'), e.recordName, Money.format(e.recordMoneyValue, withCurrency: false), Money.format(e.paidAmount, withCurrency: false), '', ''],
    ],
    footer: [
      '${context.t('owed_total')}: ${Money.format(owed)}',
      '${context.t('credits')}: ${Money.format(cr)}',
      '${context.t('statement_net')}: ${Money.format(owed - cr > 0 ? owed - cr : 0)}',
    ],
  );
}

/// Loads the resident's lines and shows the statement with copy / WhatsApp.
Future<void> showStatementSheet(
  BuildContext context, {
  required AppUser resident,
  required String apartmentName,
  String? sendToPhone,
}) async {
  const repo = BillsRepo();
  List<BillItem> debit, credit;
  try {
    debit = await repo.fetch(resident.id);
    credit = await repo.fetch(resident.id, credit: true);
  } catch (_) {
    if (context.mounted) showSnack(context, context.t('err_load'), error: true);
    return;
  }
  if (!context.mounted) return;
  final text = buildStatementText(
    context,
    resident: resident,
    apartmentName: apartmentName,
    debit: debit,
    credit: credit,
  );
  await showAppSheet<void>(
    context,
    Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            context.t('statement'),
            style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const Gap(12),
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.5),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              child: SingleChildScrollView(child: SelectableText(text)),
            ),
          ),
          const Gap(14),
          OutlinedButton.icon(
            icon: const Icon(Icons.ios_share_rounded),
            label: Text(context.t('export_file')),
            onPressed: () => showExportSheet(
              context,
              buildStatementTable(context, resident: resident, apartmentName: apartmentName, debit: debit, credit: credit),
              fileBase: 'statement_${resident.uniqueName}',
            ),
          ),
          const Gap(8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.copy_rounded),
                  label: Text(context.t('copy')),
                  onPressed: () async {
                    await Launch.copy(text);
                    if (context.mounted) showSnack(context, context.t('copied'));
                  },
                ),
              ),
              const Gap(8),
              Expanded(
                child: FilledButton.icon(
                  icon: const Icon(Icons.chat_rounded),
                  label: Text(context.t('send_whatsapp')),
                  onPressed: () => (sendToPhone == null || sendToPhone.trim().isEmpty)
                      ? Launch.whatsappShare(text)
                      : Launch.whatsapp(sendToPhone, text),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
