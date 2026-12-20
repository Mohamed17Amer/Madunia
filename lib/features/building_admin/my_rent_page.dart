import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/building/building_math.dart';
import '../../core/l10n/l10n.dart';
import '../../core/models/building_admin.dart';
import '../../core/services/building_admin_repo.dart';
import '../../core/session/session_cubit.dart';
import '../../core/utils/dates.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/ui.dart';

/// "إيجاري" — what a tenant sees when the owner linked their account to a lease.
class MyRentPage extends StatelessWidget {
  const MyRentPage({super.key});

  @override
  Widget build(BuildContext context) {
    final me = context.select((SessionCubit c) => c.state.user);
    final ref = me?.rentRef ?? '';
    final parts = ref.split('/');
    if (me == null || parts.length != 2) {
      return Scaffold(
        appBar: AppBar(title: Text(context.t('ba_my_rent'))),
        body: EmptyState(icon: Icons.key_off_rounded, title: context.t('ba_no_rent_linked')),
      );
    }
    final repo = BuildingAdminRepo(parts[0]);
    return Scaffold(
      appBar: AppBar(title: Text(context.t('ba_my_rent'))),
      body: StreamBuilder<Lease?>(
        stream: repo.watchLease(parts[1]),
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting && !snap.hasData) return const LoadingView();
          final lease = snap.data;
          if (lease == null || lease.tenantUserId != me.id) {
            return EmptyState(icon: Icons.key_off_rounded, title: context.t('ba_no_rent_linked'));
          }
          final now = DateTime.now();
          return StreamView<List<RentBill>>(
            stream: repo.watchRentsOf(lease.id),
            builder: (context, bills) {
              final due = bills.where((b) => !b.isPaid).fold(0.0, (s, b) => s + b.left);
              return Constrained(
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    StatGrid(children: [
                      StatTile(label: context.t('apartment'), value: lease.aptName, icon: Icons.door_front_door_rounded),
                      StatTile(label: context.t('ba_monthly_rent'), value: Money.format(BMath.rentFor(lease, now)), icon: Icons.key_rounded),
                      StatTile(
                        label: context.t('ba_you_owe'),
                        value: Money.format(due),
                        icon: Icons.account_balance_wallet_rounded,
                        color: due > 0 ? Theme.of(context).colorScheme.error : const Color(0xFF2E7D6B),
                      ),
                      StatTile(label: context.t('ba_end'), value: Dates.day(lease.end), icon: Icons.event_rounded),
                    ]),
                    const Gap(8),
                    Text(
                      '${context.t('ba_due_day')}: ${lease.dueDay}'
                      '${lease.increasePct > 0 && lease.increaseEvery > 0 ? ' • ${context.tf('ba_increase_info', {'pct': Money.format(lease.increasePct, withCurrency: false), 'n': lease.increaseEvery})}' : ''}',
                    ),
                    const Gap(16),
                    SectionTitle(context.t('ba_rent_months')),
                    for (final b in bills)
                      Card(
                        child: ListTile(
                          leading: Icon(
                            b.isPaid ? Icons.check_circle_rounded : Icons.schedule_rounded,
                            color: b.isPaid ? const Color(0xFF2E7D6B) : (b.isLate(now) ? Theme.of(context).colorScheme.error : const Color(0xFFC77700)),
                          ),
                          title: Text(Dates.monthLabel(b.month, ar: context.isAr)),
                          subtitle: Text(b.isPaid ? '${context.t('ba_paid_on')} ${Dates.day(b.paidAt)}' : '${context.t('ba_due')} ${Dates.day(b.due)}'),
                          trailing: MoneyText(b.amount),
                        ),
                      ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}

/// Building fees of one apartment — read only, for its manager / residents.
class AptBuildingFeesPage extends StatelessWidget {
  final String buildingId;
  final String aptId;
  const AptBuildingFeesPage({super.key, required this.buildingId, required this.aptId});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.t('ba_building_fees'))),
    body: StreamView<Map<String, MonthFees>>(
      stream: BuildingAdminRepo(buildingId).watchFees(),
      builder: (context, fees) {
        final months = fees.values.where((f) => f.items.containsKey(aptId)).toList()..sort((a, b) => b.month.compareTo(a.month));
        if (months.isEmpty) return EmptyState(icon: Icons.payments_rounded, title: context.t('ba_no_fees_yet'));
        final due = months.fold(0.0, (s, f) => s + f.items[aptId]!.left);
        return Constrained(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              StatTile(
                label: context.t('ba_you_owe'),
                value: Money.format(due),
                icon: Icons.account_balance_wallet_rounded,
                color: due > 0 ? Theme.of(context).colorScheme.error : const Color(0xFF2E7D6B),
              ),
              const Gap(12),
              for (final f in months)
                Card(
                  child: ListTile(
                    leading: Icon(
                      f.items[aptId]!.isPaid ? Icons.check_circle_rounded : Icons.schedule_rounded,
                      color: f.items[aptId]!.isPaid ? const Color(0xFF2E7D6B) : const Color(0xFFC77700),
                    ),
                    title: Text(Dates.monthLabel(BMath.parseMonth(f.month), ar: context.isAr)),
                    subtitle: Text('${context.t('ba_split_${f.mode}')} • ${context.t('ba_total')} ${Money.format(f.total)}'),
                    trailing: MoneyText(f.items[aptId]!.amount),
                  ),
                ),
            ],
          ),
        );
      },
    ),
  );
}
