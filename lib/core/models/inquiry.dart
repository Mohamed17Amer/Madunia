import '../firebase/refs.dart';

/// What the question is about.
class InquiryTopic {
  InquiryTopic._();
  static const bill = 'bill';
  static const maintenance = 'maintenance';
  static const payment = 'payment';
  static const general = 'general';
  static const all = [general, bill, maintenance, payment];
}

class InquiryStatus {
  InquiryStatus._();
  static const open = 'open'; // waiting for the manager
  static const answered = 'answered'; // manager replied
  static const closed = 'closed';
}

class InquiryMessage {
  final String byId;
  final String byName;
  final String text;
  final bool fromManager;
  final DateTime? at;

  const InquiryMessage({
    required this.byId,
    required this.byName,
    required this.text,
    this.fromManager = false,
    this.at,
  });

  factory InquiryMessage.fromMap(Map<String, dynamic> m) => InquiryMessage(
    byId: F.str(m['byId']),
    byName: F.str(m['byName']),
    text: F.str(m['text']),
    fromManager: F.boolean(m['fromManager']),
    at: F.date(m['at']),
  );

  Map<String, dynamic> toMap() => {
    'byId': byId,
    'byName': byName,
    'text': text,
    'fromManager': fromManager,
    'at': F.ts(at ?? DateTime.now()),
  };
}

/// `apartments/{id}/inquiries/{id}`: a resident's question and the replies.
class Inquiry {
  final String id;
  final String userId;
  final String userName;
  final String topic;
  final String? refId; // bill line / maintenance request id
  final String refTitle;
  final String subject;
  final String status;
  final List<InquiryMessage> messages;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const Inquiry({
    required this.id,
    required this.userId,
    required this.userName,
    required this.topic,
    required this.subject,
    this.refId,
    this.refTitle = '',
    this.status = InquiryStatus.open,
    this.messages = const [],
    this.createdAt,
    this.updatedAt,
  });

  factory Inquiry.fromMap(Map<String, dynamic> m, String id) => Inquiry(
    id: id,
    userId: F.str(m['userId']),
    userName: F.str(m['userName']),
    topic: F.str(m['topic'], InquiryTopic.general),
    refId: F.strOrNull(m['refId']),
    refTitle: F.str(m['refTitle']),
    subject: F.str(m['subject']),
    status: F.str(m['status'], InquiryStatus.open),
    messages: (m['messages'] is List ? m['messages'] as List : const [])
        .whereType<Map>()
        .map((e) => InquiryMessage.fromMap(Map<String, dynamic>.from(e)))
        .toList(),
    createdAt: F.date(m['createdAt']),
    updatedAt: F.date(m['updatedAt']),
  );

  bool get isOpen => status == InquiryStatus.open;
  bool get isClosed => status == InquiryStatus.closed;
  String get lastText => messages.isEmpty ? '' : messages.last.text;
}
