import 'package:flutter/material.dart';

import '../../core/l10n/l10n.dart';
import '../../core/l10n/labels.dart';
import '../../core/models/bill_item.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/dates.dart';
import '../../core/widgets/ui.dart';

/// Status chip for a bill line.
class BillStatusPill extends StatelessWidget {
  final BillItem item;
  final bool credit;
  const BillStatusPill(this.item, {super.key, this.credit = false});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (item.isCancelled) {
      return Pill(context.t('st_cancelled'), color: cs.outline);
    }
    if (credit) {
      return item.isPaid
          ? Pill(context.t('st_settled'), color: const Color(0xFF2E7D6B), icon: Icons.check_rounded)
          : Pill(context.t('st_credit'), color: const Color(0xFF3B6FB6));
    }
    if (item.isPaid) {
      return Pill(context.t('st_paid'), color: const Color(0xFF2E7D6B), icon: Icons.check_rounded);
    }
    if (item.isClaimed) {
      return Pill(context.t('st_claimed'), color: const Color(0xFFD28A1E), icon: Icons.hourglass_top_rounded);
    }
    if (item.paidAmount > 0) {
      return Pill(context.t('st_partial'), color: const Color(0xFF8E4FB5));
    }
    if (item.isOverdue) {
      return Pill(context.t('st_overdue'), color: cs.error, icon: Icons.schedule_rounded);
    }
    return Pill(context.t('st_pending'), color: cs.error.withValues(alpha: 0.85));
  }
}

class BillTile extends StatelessWidget {
  final BillItem item;
  final int index;
  final bool credit;
  final String? subtitle;
  final VoidCallback? onTap;
  final VoidCallback? onColorTap;

  const BillTile({
    super.key,
    required this.item,
    required this.index,
    this.credit = false,
    this.subtitle,
    this.onTap,
    this.onColorTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final base = item.colorValue != null
        ? Color(item.colorValue!)
        : ItemPalette.forKey(item.category.key);
    final faded = item.isPaid || item.isCancelled;
    final date = item.dueDate ?? item.createdAt;
    return RotatingColor(
      base: base,
      offset: index,
      builder: (context, color) => Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(width: 6, color: faded ? color.withValues(alpha: 0.35) : color),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(12, 12, 8, 12),
                    child: Row(
                      children: [
                        InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: onColorTap,
                          child: Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: color.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Icon(Labels.categoryIcon(item.category), color: color),
                          ),
                        ),
                        const Gap(12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.recordName,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  decoration: item.isCancelled ? TextDecoration.lineThrough : null,
                                ),
                              ),
                              const Gap(2),
                              Text(
                                subtitle ??
                                    [
                                      Labels.category(context, item.category),
                                      if (date != null) Dates.day(date),
                                    ].join(' · '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                              ),
                              const Gap(6),
                              Row(
                                children: [
                                  BillStatusPill(item, credit: credit),
                                  if (item.attachmentsCount > 0) ...[
                                    const Gap(8),
                                    Icon(Icons.attach_file_rounded, size: 15, color: cs.onSurfaceVariant),
                                    Text('${item.attachmentsCount}',
                                        style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                                  ],
                                ],
                              ),
                            ],
                          ),
                        ),
                        const Gap(8),
                        Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            MoneyText(
                              item.recordMoneyValue,
                              style: TextStyle(
                                fontSize: 15,
                                color: faded ? cs.onSurfaceVariant : null,
                              ),
                            ),
                            if (!credit && item.paidAmount > 0 && !item.isPaid)
                              Text(
                                '${context.t('remaining')} ${item.remaining.toStringAsFixed(0)}',
                                style: TextStyle(fontSize: 11, color: cs.error),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Filter chips for a bill list.
enum BillFilter { all, due, paid }

class BillFilterBar extends StatelessWidget {
  final BillFilter value;
  final ValueChanged<BillFilter> onChanged;
  final BillCategory? category;
  final ValueChanged<BillCategory?> onCategory;
  const BillFilterBar({
    super.key,
    required this.value,
    required this.onChanged,
    required this.category,
    required this.onCategory,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final f in BillFilter.values)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 6),
              child: ChoiceChip(
                label: Text(context.t('f_${f.name}')),
                selected: value == f,
                onSelected: (_) => onChanged(f),
              ),
            ),
          const VerticalDivider(width: 16),
          for (final c in BillCategory.values)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 6),
              child: FilterChip(
                avatar: Icon(Labels.categoryIcon(c), size: 16),
                label: Text(Labels.category(context, c)),
                selected: category == c,
                onSelected: (s) => onCategory(s ? c : null),
              ),
            ),
        ],
      ),
    );
  }
}

List<BillItem> applyBillFilter(List<BillItem> list, BillFilter f, BillCategory? c) {
  return list.where((i) {
    if (c != null && i.category != c) return false;
    return switch (f) {
      BillFilter.all => true,
      BillFilter.due => i.isOwed,
      BillFilter.paid => i.isPaid,
    };
  }).toList();
}
