import '../firebase/refs.dart';

/// `apartments/{id}/ledger/{id}` — apartment income / expense.
class LedgerEntry {
  final String id;
  final bool isIncome;
  final String title;
  final double amount;
  final String category;
  final DateTime date;
  final String note;
  final String createdByName;
  final String? linkedUserId;
  final int attachmentsCount;

  const LedgerEntry({
    required this.id,
    required this.isIncome,
    required this.title,
    required this.amount,
    required this.date,
    this.category = 'other',
    this.note = '',
    this.createdByName = '',
    this.linkedUserId,
    this.attachmentsCount = 0,
  });

  factory LedgerEntry.fromMap(Map<String, dynamic> m, String id) => LedgerEntry(
    id: id,
    isIncome: F.str(m['type']) == 'income',
    title: F.str(m['title']),
    amount: F.dbl(m['amount']),
    category: F.str(m['category'], 'other'),
    date: F.date(m['date']) ?? F.date(m['createdAt']) ?? DateTime.now(),
    note: F.str(m['note']),
    createdByName: F.str(m['createdByName']),
    linkedUserId: F.strOrNull(m['linkedUserId']),
    attachmentsCount: F.integer(m['attachmentsCount']),
  );
}

class MaintenanceStatus {
  MaintenanceStatus._();
  static const open = 'open';
  static const inProgress = 'in_progress';
  static const done = 'done';
  static const rejected = 'rejected';
  static const all = [open, inProgress, done, rejected];
}

class MaintenanceUpdate {
  final String text;
  final String byName;
  final String status;
  final DateTime? at;
  const MaintenanceUpdate({
    required this.text,
    required this.byName,
    required this.status,
    this.at,
  });

  factory MaintenanceUpdate.fromMap(Map<String, dynamic> m) => MaintenanceUpdate(
    text: F.str(m['text']),
    byName: F.str(m['byName']),
    status: F.str(m['status']),
    at: F.date(m['at']),
  );

  Map<String, dynamic> toMap() => {
    'text': text,
    'byName': byName,
    'status': status,
    'at': F.ts(at ?? DateTime.now()),
  };
}

/// `apartments/{id}/maintenance/{id}`
class MaintenanceRequest {
  final String id;
  final String title;
  final String description;
  final String place;
  final String priority; // low | normal | urgent
  final String status;
  final String createdById;
  final String createdByName;
  final double cost;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final List<MaintenanceUpdate> updates;
  final int attachmentsCount;

  const MaintenanceRequest({
    required this.id,
    required this.title,
    this.description = '',
    this.place = '',
    this.priority = 'normal',
    this.status = MaintenanceStatus.open,
    this.createdById = '',
    this.createdByName = '',
    this.cost = 0,
    this.createdAt,
    this.updatedAt,
    this.updates = const [],
    this.attachmentsCount = 0,
  });

  factory MaintenanceRequest.fromMap(Map<String, dynamic> m, String id) =>
      MaintenanceRequest(
        id: id,
        title: F.str(m['title']),
        description: F.str(m['description']),
        place: F.str(m['place']),
        priority: F.str(m['priority'], 'normal'),
        status: F.str(m['status'], MaintenanceStatus.open),
        createdById: F.str(m['createdById']),
        createdByName: F.str(m['createdByName']),
        cost: F.dbl(m['cost']),
        createdAt: F.date(m['createdAt']),
        updatedAt: F.date(m['updatedAt']),
        updates: (m['updates'] is List ? m['updates'] as List : const [])
            .whereType<Map>()
            .map((e) => MaintenanceUpdate.fromMap(Map<String, dynamic>.from(e)))
            .toList(),
        attachmentsCount: F.integer(m['attachmentsCount']),
      );

  bool get isClosed =>
      status == MaintenanceStatus.done || status == MaintenanceStatus.rejected;
}

/// `apartments/{id}/paymentClaims/{id}` — "I paid" from a resident.
class PaymentClaim {
  /// itemId of a claim that pays everything the resident owes.
  static const allItems = '*';

  final String id;
  final String userId;
  final String userName;
  final String itemId;
  final String itemName;
  final double amount;
  final String method; // instapay | wallet | cash
  final String reference;
  final String status; // pending | approved | rejected
  final String? attachmentId;
  final DateTime? createdAt;
  final String reviewNote;

  const PaymentClaim({
    required this.id,
    required this.userId,
    required this.userName,
    required this.itemId,
    required this.itemName,
    required this.amount,
    required this.method,
    this.reference = '',
    this.status = 'pending',
    this.attachmentId,
    this.createdAt,
    this.reviewNote = '',
  });

  factory PaymentClaim.fromMap(Map<String, dynamic> m, String id) => PaymentClaim(
    id: id,
    userId: F.str(m['userId']),
    userName: F.str(m['userName']),
    itemId: F.str(m['itemId']),
    itemName: F.str(m['itemName']),
    amount: F.dbl(m['amount']),
    method: F.str(m['method'], 'cash'),
    reference: F.str(m['reference']),
    status: F.str(m['status'], 'pending'),
    attachmentId: F.strOrNull(m['attachmentId']),
    createdAt: F.date(m['createdAt']),
    reviewNote: F.str(m['reviewNote']),
  );
}

/// `notifications/{id}`
class AppNotification {
  final String id;
  final String userId;
  final String title;
  final String body;
  final String type; // bill | payment | maintenance | announcement | reminder | system
  final bool read;
  final DateTime? createdAt;
  final String? apartmentId;
  final String fromName;
  /// Files attached to an announcement (AttachmentsRepo owner path).
  final String? filesPath;

  const AppNotification({
    required this.id,
    required this.userId,
    required this.title,
    required this.body,
    this.type = 'system',
    this.read = false,
    this.createdAt,
    this.apartmentId,
    this.fromName = '',
    this.filesPath,
  });

  factory AppNotification.fromMap(Map<String, dynamic> m, String id) =>
      AppNotification(
        id: id,
        userId: F.str(m['userId']),
        title: F.str(m['title']),
        body: F.str(m['body']),
        type: F.str(m['type'], 'system'),
        read: F.boolean(m['read']),
        createdAt: F.date(m['createdAt']),
        apartmentId: F.strOrNull(m['apartmentId']),
        fromName: F.str(m['fromName']),
        filesPath: F.strOrNull(m['filesPath']),
      );
}

/// `apartments/{id}/activity/{id}` — append-only audit line.
class ActivityEntry {
  final String id;
  final String actorName;
  final String action;
  final String details;
  final DateTime? createdAt;

  const ActivityEntry({
    required this.id,
    required this.actorName,
    required this.action,
    this.details = '',
    this.createdAt,
  });

  factory ActivityEntry.fromMap(Map<String, dynamic> m, String id) =>
      ActivityEntry(
        id: id,
        actorName: F.str(m['actorName']),
        action: F.str(m['action']),
        details: F.str(m['details']),
        createdAt: F.date(m['createdAt']),
      );
}

/// `attachments/{id}` metadata. The bytes live in `attachments/{id}/chunks`.
class AttachmentMeta {
  final String id;
  final String ownerPath;
  final String name;
  final String mime;
  final int size;
  final int chunkCount;
  final String uploadedByName;
  final DateTime? createdAt;

  const AttachmentMeta({
    required this.id,
    required this.ownerPath,
    required this.name,
    required this.mime,
    required this.size,
    required this.chunkCount,
    this.uploadedByName = '',
    this.createdAt,
  });

  factory AttachmentMeta.fromMap(Map<String, dynamic> m, String id) =>
      AttachmentMeta(
        id: id,
        ownerPath: F.str(m['ownerPath']),
        name: F.str(m['name']),
        mime: F.str(m['mime'], 'image/jpeg'),
        size: F.integer(m['size']),
        chunkCount: F.integer(m['chunkCount'], 1),
        uploadedByName: F.str(m['uploadedByName']),
        createdAt: F.date(m['createdAt']),
      );

  bool get isImage => mime.startsWith('image/');
}
