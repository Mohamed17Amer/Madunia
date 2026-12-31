import 'package:cloud_firestore/cloud_firestore.dart';

import '../firebase/refs.dart';

/// A plan the platform owner sells (`plans/{id}`). Editable any time; a
/// subscription keeps a copy of the plan's name and limits from the day it
/// was activated.
class SubPlan {
  final String id;
  final String name;
  /// apartment | building
  final String scope;
  final double price;
  final int months; // one period
  final int maxResidents; // 0 = no limit (apartment plans)
  final int maxApartments; // 0 = no limit (building plans)
  final List<String> features; // free text lines shown to customers
  final bool active;
  final int order;

  const SubPlan({
    required this.id,
    required this.name,
    this.scope = 'apartment',
    this.price = 0,
    this.months = 1,
    this.maxResidents = 0,
    this.maxApartments = 0,
    this.features = const [],
    this.active = true,
    this.order = 0,
  });

  factory SubPlan.fromMap(Map<String, dynamic> m, String id) => SubPlan(
    id: id,
    name: F.str(m['name'], id),
    scope: F.str(m['scope'], 'apartment'),
    price: F.dbl(m['price']),
    months: F.integer(m['months'], 1).clamp(1, 60),
    maxResidents: F.integer(m['maxResidents']),
    maxApartments: F.integer(m['maxApartments']),
    features: F.strList(m['features']),
    active: F.boolean(m['active'], true),
    order: F.integer(m['order']),
  );

  Map<String, dynamic> toMap() => {
    'name': name.trim(),
    'scope': scope,
    'price': price,
    'months': months,
    'maxResidents': maxResidents,
    'maxApartments': maxApartments,
    'features': features.where((f) => f.trim().isNotEmpty).map((f) => f.trim()).toList(),
    'active': active,
    'order': order,
    'updatedAt': FieldValue.serverTimestamp(),
  };
}

enum SubStatus { exempt, trial, active, grace, expired }

/// The subscription of one apartment or building (`apartments/{id}.sub`,
/// `buildings/{id}.sub`). Only places the platform owner marked [required]
/// are affected; everyone else keeps working as before.
class Subscription {
  final bool required;
  final String planId;
  final String planName;
  final DateTime? startsAt;
  final DateTime? endsAt;
  final DateTime? trialEndsAt;
  final int graceDays;
  final int maxResidents;
  final int maxApartments;
  final String note;
  final String updatedByName;
  /// Copied from the plan when activated: price for [planMonths] months.
  final double planPrice;
  final int planMonths;

  const Subscription({
    this.required = false,
    this.planId = '',
    this.planName = '',
    this.startsAt,
    this.endsAt,
    this.trialEndsAt,
    this.graceDays = 7,
    this.maxResidents = 0,
    this.maxApartments = 0,
    this.note = '',
    this.updatedByName = '',
    this.planPrice = 0,
    this.planMonths = 1,
  });

  /// What the apartment pays per month (split on residents on the 28th).
  double get monthlyFee => planMonths <= 0 ? planPrice : planPrice / planMonths;

  static const none = Subscription();

  factory Subscription.fromMap(Map<String, dynamic> m) => Subscription(
    required: F.boolean(m['required']),
    planId: F.str(m['planId']),
    planName: F.str(m['planName']),
    startsAt: F.date(m['startsAt']),
    endsAt: F.date(m['endsAt']),
    trialEndsAt: F.date(m['trialEndsAt']),
    graceDays: F.integer(m['graceDays'], 7).clamp(0, 90),
    maxResidents: F.integer(m['maxResidents']),
    maxApartments: F.integer(m['maxApartments']),
    note: F.str(m['note']),
    updatedByName: F.str(m['updatedByName']),
    planPrice: F.dbl(m['planPrice']),
    planMonths: F.integer(m['planMonths'], 1).clamp(1, 60),
  );

  /// The paid end, or the trial end, whichever is later.
  DateTime? get paidOrTrialEnd {
    final a = endsAt;
    final b = trialEndsAt;
    if (a == null) return b;
    if (b == null) return a;
    return a.isAfter(b) ? a : b;
  }

  SubStatus status([DateTime? at]) {
    if (!required) return SubStatus.exempt;
    final now = at ?? DateTime.now();
    final paid = endsAt;
    if (paid != null && now.isBefore(paid)) return SubStatus.active;
    final trial = trialEndsAt;
    if (trial != null && now.isBefore(trial) && (paid == null || trial.isAfter(paid))) return SubStatus.trial;
    final end = paidOrTrialEnd;
    if (end != null && now.isBefore(end.add(Duration(days: graceDays)))) return SubStatus.grace;
    return SubStatus.expired;
  }

  /// No adding / editing (data stays visible).
  bool readOnly([DateTime? at]) => status(at) == SubStatus.expired;

  /// Days until the trial / paid period ends (negative = past it).
  int? daysLeft([DateTime? at]) {
    final end = paidOrTrialEnd;
    if (end == null) return null;
    final now = at ?? DateTime.now();
    return end.difference(DateTime(now.year, now.month, now.day)).inDays;
  }

  /// Show a reminder: trial/active ending within [days], grace, or expired.
  bool needsAttention([DateTime? at, int days = 7]) {
    final s = status(at);
    if (s == SubStatus.exempt) return false;
    if (s == SubStatus.grace || s == SubStatus.expired) return true;
    final d = daysLeft(at);
    return d != null && d <= days;
  }
}

/// Platform owner's payment details and defaults (`platform/subscriptions`).
class SubSettings {
  final String instapay;
  final String wallet;
  final String whatsapp;
  final String note;
  final int trialDays;
  final int graceDays;

  const SubSettings({
    this.instapay = '',
    this.wallet = '',
    this.whatsapp = '',
    this.note = '',
    this.trialDays = 30,
    this.graceDays = 7,
  });

  factory SubSettings.fromMap(Map<String, dynamic> m) => SubSettings(
    instapay: F.str(m['instapay']),
    wallet: F.str(m['wallet']),
    whatsapp: F.str(m['whatsapp']),
    note: F.str(m['note']),
    trialDays: F.integer(m['trialDays'], 30).clamp(0, 365),
    graceDays: F.integer(m['graceDays'], 7).clamp(0, 90),
  );

  Map<String, dynamic> toMap() => {
    'instapay': instapay.trim(),
    'wallet': wallet.trim(),
    'whatsapp': whatsapp.trim(),
    'note': note.trim(),
    'trialDays': trialDays,
    'graceDays': graceDays,
    'updatedAt': FieldValue.serverTimestamp(),
  };
}

/// One payment the platform owner recorded (`subPayments/{id}`).
class SubPayment {
  final String id;
  final String targetType; // apartment | building
  final String targetId;
  final String targetName;
  final String planName;
  final double amount;
  final String method;
  final int months;
  final DateTime? from;
  final DateTime? to;
  final String note;
  final String byName;
  final DateTime? createdAt;

  const SubPayment({
    required this.id,
    required this.targetType,
    required this.targetId,
    this.targetName = '',
    this.planName = '',
    this.amount = 0,
    this.method = '',
    this.months = 0,
    this.from,
    this.to,
    this.note = '',
    this.byName = '',
    this.createdAt,
  });

  factory SubPayment.fromMap(Map<String, dynamic> m, String id) => SubPayment(
    id: id,
    targetType: F.str(m['targetType'], 'apartment'),
    targetId: F.str(m['targetId']),
    targetName: F.str(m['targetName']),
    planName: F.str(m['planName']),
    amount: F.dbl(m['amount']),
    method: F.str(m['method']),
    months: F.integer(m['months']),
    from: F.date(m['from']),
    to: F.date(m['to']),
    note: F.str(m['note']),
    byName: F.str(m['byName']),
    createdAt: F.date(m['createdAt']),
  );
}

/// A customer asking to subscribe / renew (`subRequests/{id}`).
class SubRequest {
  final String id;
  final String targetType;
  final String targetId;
  final String targetName;
  final String requesterId;
  final String requesterName;
  final String phone;
  final String planId;
  final String planName;
  final String message;
  final bool done;
  final DateTime? createdAt;

  const SubRequest({
    required this.id,
    required this.targetType,
    required this.targetId,
    this.targetName = '',
    this.requesterId = '',
    this.requesterName = '',
    this.phone = '',
    this.planId = '',
    this.planName = '',
    this.message = '',
    this.done = false,
    this.createdAt,
  });

  factory SubRequest.fromMap(Map<String, dynamic> m, String id) => SubRequest(
    id: id,
    targetType: F.str(m['targetType'], 'apartment'),
    targetId: F.str(m['targetId']),
    targetName: F.str(m['targetName']),
    requesterId: F.str(m['requesterId']),
    requesterName: F.str(m['requesterName']),
    phone: F.str(m['phone']),
    planId: F.str(m['planId']),
    planName: F.str(m['planName']),
    message: F.str(m['message']),
    done: F.boolean(m['done']),
    createdAt: F.date(m['createdAt']),
  );
}
