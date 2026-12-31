import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/building/building_math.dart';
import '../../core/l10n/l10n.dart';
import '../../core/models/apartment.dart';
import '../../core/models/building_admin.dart';
import '../../core/notify/local_notifier.dart';
import '../../core/services/building_admin_repo.dart';
import '../../core/services/places_repo.dart';
import '../../core/utils/dates.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/ui.dart';

/// Everything the owner-mode screens need, kept live from Firestore
/// (cache first, so it opens instantly offline).
class AdminData extends ChangeNotifier {
  final String buildingId;
  final BuildingAdminRepo repo;
  AdminData(this.buildingId) : repo = BuildingAdminRepo(buildingId) {
    _subs = [
      const PlacesRepo().watchApartments(buildingId: buildingId).listen((v) => _set(() => apartments = v..sort((a, b) => a.name.compareTo(b.name)))),
      repo.watchUnits().listen((v) => _set(() => units = v)),
      repo.watchLeases().listen((v) => _set(() => leases = v)),
      repo.watchRents().listen((v) => _set(() => rents = v)),
      repo.watchExpenses().listen((v) => _set(() => expenses = v)),
      repo.watchFees().listen((v) => _set(() => fees = v)),
      repo.watchMaint().listen((v) => _set(() => maint = v)),
      repo.watchStaff().listen((v) => _set(() => staff = v)),
    ];
  }

  late final List<StreamSubscription<dynamic>> _subs;
  /// The building's subscription ended (after grace): look, do not change.
  bool readOnly = false;
  List<Apartment>? apartments;
  Map<String, UnitInfo> units = {};
  List<Lease>? leases;
  List<RentBill>? rents;
  List<CommonExpense> expenses = [];
  Map<String, MonthFees> fees = {};
  List<MaintTask> maint = [];
  List<StaffMember> staff = [];
  bool _rentsChecked = false;

  bool get ready => apartments != null && leases != null && rents != null;

  void _set(VoidCallback f) {
    f();
    notifyListeners();
    if (!_rentsChecked && leases != null && rents != null) {
      _rentsChecked = true;
      // monthly rent bills are created automatically when the owner opens the screen
      unawaited(repo.ensureRents(leases!, rents!, DateTime.now()).catchError((_) => 0));
    }
  }

  UnitInfo unit(String aptId) => units[aptId] ?? UnitInfo(aptId: aptId);
  List<UnitInfo> get allUnits => [for (final a in apartments ?? const <Apartment>[]) unit(a.id)];
  String aptName(String id) => (apartments ?? const <Apartment>[]).where((a) => a.id == id).map((a) => a.name).firstOrNull ?? id;
  Lease? leaseOf(String aptId) => (leases ?? const <Lease>[]).where((l) => l.aptId == aptId && l.active).firstOrNull;

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }
}

/// Phone reminders: upkeep the day before it is due, contracts 30 days before they end.
Future<void> scheduleOwnerReminders(BuildContext context, AdminData d) async {
  if (!LocalNotifier.supported) return;
  final n = LocalNotifier.instance;
  final now = DateTime.now();
  final upkeepTitle = context.t('ba_maint_due_title');
  final leaseTitle = context.t('ba_lease_end_title');
  for (final t in d.maint) {
    final at = DateTime(t.nextDue.year, t.nextDue.month, t.nextDue.day - 1, 9);
    if (at.isAfter(now)) {
      await n.schedule(NotifyIds.buildingMaint + t.id.hashCode.abs() % 1000, at, upkeepTitle, '${t.title} — ${Dates.day(t.nextDue)}');
    }
  }
  for (final l in d.leases ?? const <Lease>[]) {
    if (!l.active) continue;
    final at = DateTime(l.end.year, l.end.month, l.end.day - 30, 9);
    if (at.isAfter(now)) {
      await n.schedule(NotifyIds.leaseEnd + l.id.hashCode.abs() % 1000, at, leaseTitle, '${l.aptName} — ${l.tenantName} — ${Dates.day(l.end)}');
    }
  }
}

/// Opens an editing sheet unless the building is read-only (subscription).
Future<void> adminSheet(BuildContext context, AdminData d, Widget child, {bool scroll = true}) {
  if (d.readOnly) {
    showSnack(context, context.t('sub_read_only'), error: true);
    return Future.value();
  }
  return showAppSheet<void>(context, child, scroll: scroll);
}

// ---------- small form helpers ----------

Widget baField(TextEditingController c, String label, {IconData? icon, TextInputType? type, int maxLines = 1}) => Padding(
  padding: const EdgeInsets.only(bottom: 10),
  child: TextField(
    controller: c,
    keyboardType: type,
    maxLines: maxLines,
    decoration: InputDecoration(labelText: label, prefixIcon: icon == null ? null : Icon(icon)),
  ),
);

Widget baNumField(TextEditingController c, String label, {IconData? icon, String? suffix}) => Padding(
  padding: const EdgeInsets.only(bottom: 10),
  child: TextField(
    controller: c,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    textDirection: TextDirection.ltr,
    decoration: InputDecoration(labelText: label, suffixText: suffix, prefixIcon: icon == null ? null : Icon(icon)),
  ),
);

double numOf(TextEditingController c) => Money.parse(c.text) ?? 0;

String numText(num v) => v == 0 ? '' : Money.format(v, withCurrency: false).replaceAll(',', '');

class DateButton extends StatelessWidget {
  final String label;
  final DateTime value;
  final ValueChanged<DateTime> onChanged;
  const DateButton({super.key, required this.label, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: OutlinedButton.icon(
      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48), alignment: AlignmentDirectional.centerStart),
      icon: const Icon(Icons.event_rounded),
      label: Text('$label: ${Dates.day(value)}'),
      onPressed: () async {
        final d = await showDatePicker(context: context, firstDate: DateTime(2010), lastDate: DateTime(2100), initialDate: value);
        if (d != null) onChanged(d);
      },
    ),
  );
}

/// Month switcher: ‹ ديسمبر 2026 ›
class MonthSwitcher extends StatelessWidget {
  final DateTime month;
  final ValueChanged<DateTime> onChanged;
  const MonthSwitcher({super.key, required this.month, required this.onChanged});

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      IconButton(
        icon: const Icon(Icons.chevron_left_rounded),
        onPressed: () => onChanged(DateTime(month.year, month.month - 1)),
      ),
      Text(Dates.monthLabel(month, ar: context.isAr), style: Theme.of(context).textTheme.titleMedium),
      IconButton(
        icon: const Icon(Icons.chevron_right_rounded),
        onPressed: () => onChanged(DateTime(month.year, month.month + 1)),
      ),
    ],
  );
}

Color dueColor(BuildContext context, int daysLeft) {
  if (daysLeft < 0) return Theme.of(context).colorScheme.error;
  if (daysLeft <= 7) return const Color(0xFFC77700);
  return const Color(0xFF2E7D6B);
}

String daysLeftText(BuildContext context, int days) => days < 0
    ? context.tf('ba_days_late', {'n': -days})
    : days == 0
        ? context.t('ba_today')
        : context.tf('ba_days_left', {'n': days});

String monthKeyOf(DateTime d) => BMath.monthKey(d);
