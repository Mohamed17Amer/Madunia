import 'package:flutter/material.dart';

import '../models/app_user.dart';
import '../models/bill_item.dart';
import '../models/records.dart';
import 'l10n.dart';

class Labels {
  Labels._();

  static String category(BuildContext c, BillCategory cat) => c.t('cat_${cat.key}');

  static IconData categoryIcon(BillCategory cat) => switch (cat) {
    BillCategory.rent => Icons.key_rounded,
    BillCategory.electricity => Icons.bolt_rounded,
    BillCategory.internet => Icons.wifi_rounded,
    BillCategory.water => Icons.water_drop_rounded,
    BillCategory.gas => Icons.local_fire_department_rounded,
    BillCategory.phone => Icons.phone_rounded,
    BillCategory.cleaning => Icons.cleaning_services_rounded,
    BillCategory.maintenance => Icons.build_rounded,
    BillCategory.furniture => Icons.chair_rounded,
    BillCategory.other => Icons.receipt_long_rounded,
  };

  static String role(BuildContext c, UserRole r) => c.t('role_${r.key}');

  static IconData roleIcon(UserRole r) => switch (r) {
    UserRole.resident => Icons.person_rounded,
    UserRole.manager => Icons.manage_accounts_rounded,
    UserRole.buildingOwner => Icons.apartment_rounded,
    UserRole.platformOwner => Icons.admin_panel_settings_rounded,
  };

  static String maintenanceStatus(BuildContext c, String s) => c.t('ms_$s');

  static Color maintenanceColor(ColorScheme cs, String s) => switch (s) {
    MaintenanceStatus.open => cs.error,
    MaintenanceStatus.inProgress => const Color(0xFFD28A1E),
    MaintenanceStatus.done => const Color(0xFF2E7D6B),
    _ => cs.outline,
  };

  static String priority(BuildContext c, String p) => c.t('prio_$p');

  /// Built-in methods are translated; a manager's own method is stored by its name.
  static String method(BuildContext c, String m) {
    if (m.isEmpty) return '-';
    final s = c.t('pay_$m');
    return s == 'pay_$m' ? m : s;
  }

  static IconData methodIcon(String m) => switch (m) {
    'instapay' => Icons.flash_on_rounded,
    'wallet' => Icons.account_balance_wallet_rounded,
    'bank' => Icons.account_balance_rounded,
    _ => Icons.payments_rounded,
  };

  static String ledgerCategory(BuildContext c, String k) {
    final key = 'cat_$k';
    final s = c.t(key);
    return s == key ? k : s;
  }
}
