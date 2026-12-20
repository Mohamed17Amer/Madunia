import '../firebase/refs.dart';

/// One extra way to pay that the manager adds (Fawry, bank app, Telda,
/// another wallet ...). [kind]: link | ussd | phone | copy.
class PayMethod {
  final String id;
  final String label;
  final String kind;
  /// link: URL · ussd: code with {n} (number) and {a} (amount) · phone / copy: the text
  final String value;
  /// link only: open inside Madunia instead of the other app / browser.
  final bool inside;
  const PayMethod({required this.id, required this.label, this.kind = 'link', this.value = '', this.inside = false});

  factory PayMethod.fromMap(Map<String, dynamic> m) => PayMethod(
    id: F.str(m['id']),
    label: F.str(m['label']),
    kind: F.str(m['kind']).isEmpty ? 'link' : F.str(m['kind']),
    value: F.str(m['value']),
    inside: m['inside'] == true,
  );

  Map<String, dynamic> toMap() => {'id': id, 'label': label.trim(), 'kind': kind, 'value': value.trim(), 'inside': inside};
}

class PaymentInfo {
  final String instapayHandle; // e.g. name@instapay
  final String instapayLink; // e.g. https://ipn.eg/S/...
  final String walletNumber;
  final String walletName; // Vodafone Cash, Orange Cash, ...
  /// Dial code for the wallet with {n} = number and {a} = amount,
  /// e.g. Vodafone Cash "*9*7*{n}*{a}#". Empty = no dial button.
  final String walletUssd;
  final String cashNote; // where / when to hand cash
  /// Open the InstaPay link inside Madunia instead of the InstaPay app.
  final bool instapayInside;
  final List<PayMethod> extras;

  const PaymentInfo({
    this.instapayHandle = '',
    this.instapayLink = '',
    this.walletNumber = '',
    this.walletName = '',
    this.walletUssd = '',
    this.cashNote = '',
    this.instapayInside = false,
    this.extras = const [],
  });

  factory PaymentInfo.fromMap(Map<String, dynamic> m) => PaymentInfo(
    instapayHandle: F.str(m['instapayHandle']),
    instapayLink: F.str(m['instapayLink']),
    walletNumber: F.str(m['walletNumber']),
    walletName: F.str(m['walletName']),
    walletUssd: F.str(m['walletUssd']),
    cashNote: F.str(m['cashNote']),
    instapayInside: m['instapayInside'] == true,
    extras: [
      for (final e in (m['extras'] as List? ?? const []))
        if (e is Map) PayMethod.fromMap(Map<String, dynamic>.from(e)),
    ],
  );

  Map<String, dynamic> toMap() => {
    'instapayHandle': instapayHandle.trim(),
    'instapayLink': instapayLink.trim(),
    'walletNumber': walletNumber.trim(),
    'walletName': walletName.trim(),
    'walletUssd': walletUssd.trim(),
    'cashNote': cashNote.trim(),
    'instapayInside': instapayInside,
    'extras': extras.where((e) => e.label.trim().isNotEmpty).map((e) => e.toMap()).toList(),
  };

  bool get hasInstapay =>
      instapayHandle.trim().isNotEmpty || instapayLink.trim().isNotEmpty;
  bool get hasWallet => walletNumber.trim().isNotEmpty;

  /// Ready-made dial codes the manager can pick (editable).
  static const ussdPresets = <String, String>{
    'Vodafone Cash': '*9*7*{n}*{a}#',
  };

  /// A known code from the wallet's name when the manager left the code
  /// empty (e.g. "Vodafone Cash" / "فودافون كاش").
  static String guessUssd(String walletName) {
    final n = walletName.toLowerCase();
    if (n.contains('vodafone') || n.contains('فودافون')) return ussdPresets['Vodafone Cash']!;
    return '';
  }

  /// [template] with the number and amount filled in.
  static String fillUssd(String template, {String number = '', double? amount}) {
    final a = amount == null ? '' : (amount % 1 == 0 ? amount.toStringAsFixed(0) : amount.toStringAsFixed(2));
    return template.replaceAll('{n}', number.replaceAll(RegExp(r'[^0-9]'), '')).replaceAll('{a}', a);
  }
}

/// `apartments/{id}`
class Apartment {
  final String id;
  final String name;
  final String? buildingId;
  final String? managerId;
  final String floor;
  final String address;
  final int dueDay; // day of month rent is due
  final PaymentInfo payment;
  final List<String> rules;
  final bool shareLedgerWithResidents;
  final bool residentsSeeEachOther;
  final bool autoIncomeOnConfirm;
  final DateTime? createdAt;
  final bool isDemo;
  /// Stories: 'open' (post directly), 'approval' (manager approves), 'off'.
  final String storiesMode;
  /// Apartment group chat on/off.
  final bool chatEnabled;

  const Apartment({
    required this.id,
    required this.name,
    this.buildingId,
    this.managerId,
    this.floor = '',
    this.address = '',
    this.dueDay = 5,
    this.payment = const PaymentInfo(),
    this.rules = const [],
    this.shareLedgerWithResidents = true,
    this.residentsSeeEachOther = false,
    this.autoIncomeOnConfirm = true,
    this.createdAt,
    this.isDemo = false,
    this.storiesMode = 'open',
    this.chatEnabled = true,
  });

  factory Apartment.fromMap(Map<String, dynamic> m, String id) => Apartment(
    id: id,
    name: F.str(m['name'], id),
    buildingId: F.strOrNull(m['buildingId']),
    managerId: F.strOrNull(m['managerId']),
    floor: F.str(m['floor']),
    address: F.str(m['address']),
    dueDay: F.integer(m['dueDay'], 5).clamp(1, 28),
    payment: PaymentInfo.fromMap(F.map(m['payment'])),
    rules: F.strList(m['rules']),
    shareLedgerWithResidents: F.boolean(m['shareLedgerWithResidents'], true),
    residentsSeeEachOther: F.boolean(m['residentsSeeEachOther']),
    autoIncomeOnConfirm: F.boolean(m['autoIncomeOnConfirm'], true),
    createdAt: F.date(m['createdAt']),
    isDemo: F.boolean(m['isDemo']),
    storiesMode: F.str(m['storiesMode'], 'open'),
    chatEnabled: F.boolean(m['chatEnabled'], true),
  );

  /// Placeholder used when a v1 user has no apartment document yet.
  factory Apartment.legacyPlaceholder() => const Apartment(
    id: Refs.legacyApartmentId,
    name: 'الشقة',
    rules: defaultRules,
  );

  /// The rules that were hard-coded in v1, now editable per apartment.
  static const defaultRules = <String>[
    'يتم إمهال فترة لتحويل الإيجار من يوم 1 إلى يوم 4 من كل شهر.',
    'يتم تسليم الإيجار لصاحب السكن يوم 5 من كل شهر.',
    'عدم التأخير في سداد فواتير الكهرباء والتليفون الأرضي والإنترنت.',
    'يتم إخبار مدير الشقة مع كل تجديد لباقة الإنترنت لمن يريد الاشتراك.',
    'التحويل عن طريق إنستاباي أو المحفظة، وبعدها اضغط "دفعت" وارفع صورة التحويل.',
    'لو طلب الصيانة ما اتردش عليه خلال 3 أيام، اطلب مقابلة مدير الشقة.',
  ];
}

/// `buildings/{id}` — a building or a compound owned by a building owner.
class Building {
  final String id;
  final String name;
  final String kind; // building | compound
  final String address;
  final String ownerId;
  final String notes;
  final DateTime? createdAt;

  const Building({
    required this.id,
    required this.name,
    this.kind = 'building',
    this.address = '',
    this.ownerId = '',
    this.notes = '',
    this.createdAt,
  });

  factory Building.fromMap(Map<String, dynamic> m, String id) => Building(
    id: id,
    name: F.str(m['name'], id),
    kind: F.str(m['kind'], 'building'),
    address: F.str(m['address']),
    ownerId: F.str(m['ownerId']),
    notes: F.str(m['notes']),
    createdAt: F.date(m['createdAt']),
  );

  bool get isCompound => kind == 'compound';
}
