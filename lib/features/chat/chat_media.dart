
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../core/services/attachments_repo.dart';

/// Loads (and keeps in memory) the bytes of a chat / story attachment.
class ChatMedia {
  ChatMedia._();
  static final Map<String, Future<Uint8List>> _cache = {};

  static Future<Uint8List> bytes(String attachmentId) => _cache.putIfAbsent(attachmentId, () async {
    final meta = await const AttachmentsRepo().getMeta(attachmentId);
    if (meta == null) throw StateError('missing');
    return const AttachmentsRepo().load(meta);
  });
}

class ChatImage extends StatelessWidget {
  final String attachmentId;
  final double? width;
  final double? height;
  final BoxFit fit;
  const ChatImage({super.key, required this.attachmentId, this.width, this.height, this.fit = BoxFit.cover});

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: ChatMedia.bytes(attachmentId),
    builder: (context, s) {
      if (s.hasError) return SizedBox(width: width, height: height, child: const Icon(Icons.broken_image_rounded));
      if (!s.hasData) {
        return SizedBox(width: width, height: height ?? 120, child: const Center(child: CircularProgressIndicator(strokeWidth: 2)));
      }
      return Image.memory(s.data!, width: width, height: height, fit: fit, gaplessPlayback: true);
    },
  );
}

/// Small built-in emoji + sticker sets (no extra package / download).
class ChatEmoji {
  ChatEmoji._();
  static const emojis = [
    '😀', '😂', '🤣', '😊', '😍', '😘', '😎', '🤩', '🥳', '😇', '🙂', '😉', '😅', '😜', '🤔', '🤨', '😐', '🙄',
    '😴', '😢', '😭', '😡', '🤯', '😱', '🥺', '🤗', '🤝', '👍', '👎', '👏', '🙏', '💪', '👌', '✌️', '🤞', '👋',
    '❤️', '🧡', '💛', '💚', '💙', '💜', '🖤', '💔', '💯', '🔥', '✨', '⭐', '🎉', '🎂', '🎁', '☕', '🍕', '🍔',
    '🏠', '🏢', '🔑', '💡', '🚿', '🧹', '🔧', '🛠️', '💵', '💳', '📅', '⏰', '✅', '❌', '⚠️', '📌', '📎', '📞',
  ];
  static const stickers = [
    '🏠', '🎉', '💸', '🙏', '👍', '😂', '🥳', '😴', '🔧', '🧹', '☕', '❤️', '🤝', '🔥', '⏰', '✅',
  ];
}
