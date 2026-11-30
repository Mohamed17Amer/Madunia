import '../firebase/refs.dart';

/// `chats/{id}` — apartment group chat (`apt_<aptId>`), a direct chat
/// (`dm_<uidA>_<uidB>`) or a custom room.
class Chat {
  final String id;
  final String type; // apt | direct | room
  final String name;
  final String? apartmentId;
  final List<String> members;
  final List<String> admins;
  final Map<String, String> names; // uid -> display name (for direct chats)
  final String lastText;
  final String lastFromId;
  final DateTime? lastAt;
  final Map<String, DateTime> readAt;
  final int? color;

  const Chat({
    required this.id,
    required this.type,
    this.name = '',
    this.apartmentId,
    this.members = const [],
    this.admins = const [],
    this.names = const {},
    this.lastText = '',
    this.lastFromId = '',
    this.lastAt,
    this.readAt = const {},
    this.color,
  });

  bool get isApt => type == 'apt';
  bool get isDirect => type == 'direct';

  factory Chat.fromMap(Map<String, dynamic> m, String id) {
    final read = <String, DateTime>{};
    F.map(m['readAt']).forEach((k, v) {
      final d = F.date(v);
      if (d != null) read[k] = d;
    });
    return Chat(
      id: id,
      type: F.str(m['type'], 'room'),
      name: F.str(m['name']),
      apartmentId: F.strOrNull(m['apartmentId']),
      members: F.strList(m['members']),
      admins: F.strList(m['admins']),
      names: F.map(m['names']).map((k, v) => MapEntry(k, v.toString())),
      lastText: F.str(m['lastText']),
      lastFromId: F.str(m['lastFromId']),
      lastAt: F.date(m['lastAt']),
      readAt: read,
      color: m['color'] is int ? m['color'] as int : null,
    );
  }

  /// Title for [meId]: the other person's name in a direct chat.
  String titleFor(String meId) {
    if (!isDirect) return name;
    for (final e in names.entries) {
      if (e.key != meId) return e.value;
    }
    return name;
  }

  bool unreadFor(String uid) {
    if (lastAt == null || lastFromId == uid || lastFromId.isEmpty) return false;
    final r = readAt[uid];
    return r == null || r.isBefore(lastAt!);
  }

  /// How many of the other members have opened the chat after [t].
  int seenCount(DateTime? t, String fromId) {
    if (t == null) return 0;
    return members.where((u) => u != fromId && !(readAt[u]?.isBefore(t) ?? true)).length;
  }
}

/// `chats/{id}/messages/{id}`
class ChatMessage {
  final String id;
  final String fromId;
  final String fromName;
  final String type; // text | image | file | voice | sticker | system
  final String text;
  final String? attachmentId;
  final String fileName;
  final String mime;
  final int durationMs;
  final DateTime? createdAt;
  final bool deleted;
  final String? replyToText;

  const ChatMessage({
    required this.id,
    required this.fromId,
    required this.fromName,
    this.type = 'text',
    this.text = '',
    this.attachmentId,
    this.fileName = '',
    this.mime = '',
    this.durationMs = 0,
    this.createdAt,
    this.deleted = false,
    this.replyToText,
  });

  factory ChatMessage.fromMap(Map<String, dynamic> m, String id) => ChatMessage(
    id: id,
    fromId: F.str(m['fromId']),
    fromName: F.str(m['fromName']),
    type: F.str(m['type'], 'text'),
    text: F.str(m['text']),
    attachmentId: F.strOrNull(m['attachmentId']),
    fileName: F.str(m['fileName']),
    mime: F.str(m['mime']),
    durationMs: F.integer(m['durationMs']),
    createdAt: F.date(m['createdAt']) ?? DateTime.now(),
    deleted: F.boolean(m['deleted']),
    replyToText: F.strOrNull(m['replyToText']),
  );
}

/// `stories/{id}` — disappears after 24 hours.
class Story {
  final String id;
  final String apartmentId;
  final String? chatId; // shown to that room only
  final String byId;
  final String byName;
  final String text;
  final int color;
  final String? attachmentId;
  final String status; // approved | pending | rejected
  final DateTime? createdAt;
  final DateTime? expiresAt;
  final List<String> viewers;

  const Story({
    required this.id,
    required this.apartmentId,
    this.chatId,
    required this.byId,
    required this.byName,
    this.text = '',
    this.color = 0xFF2F6F5E,
    this.attachmentId,
    this.status = 'approved',
    this.createdAt,
    this.expiresAt,
    this.viewers = const [],
  });

  bool get live => status == 'approved' && (expiresAt?.isAfter(DateTime.now()) ?? false);

  factory Story.fromMap(Map<String, dynamic> m, String id) => Story(
    id: id,
    apartmentId: F.str(m['apartmentId']),
    chatId: F.strOrNull(m['chatId']),
    byId: F.str(m['byId']),
    byName: F.str(m['byName']),
    text: F.str(m['text']),
    color: m['color'] is int ? m['color'] as int : 0xFF2F6F5E,
    attachmentId: F.strOrNull(m['attachmentId']),
    status: F.str(m['status'], 'approved'),
    createdAt: F.date(m['createdAt']),
    expiresAt: F.date(m['expiresAt']),
    viewers: F.strList(m['viewers']),
  );
}
