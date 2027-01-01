import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n/l10n.dart';
import '../../core/l10n/labels.dart';
import '../../core/media/voice.dart';
import '../../core/models/apartment.dart';
import '../../core/models/app_user.dart';
import '../../core/models/bill_item.dart';
import '../../core/models/chat.dart';
import '../../core/router/nav.dart';
import '../../core/services/attachments_repo.dart';
import '../../core/services/chat_repo.dart';
import '../../core/services/places_repo.dart';
import '../../core/services/sub_share_service.dart';
import '../../core/services/users_repo.dart';
import '../../core/session/session_cubit.dart';
import '../../core/utils/arabic.dart';
import '../../core/utils/dates.dart';
import '../../core/utils/launch.dart';
import '../../core/widgets/attachments.dart';
import '../../core/widgets/ui.dart';
import 'chat_media.dart';
import 'stories.dart';

const _repo = ChatRepo();

/// People [me] may chat with: same apartment (+ its manager), the building
/// owner of my building; owners see the people in their buildings; the
/// platform owner sees everyone.
List<AppUser> chatContacts(AppUser me, List<AppUser> all, List<Apartment> apts) {
  final myApt = apts.where((a) => a.id == me.apartmentId).firstOrNull;
  final ownerAptIds = me.isPlatformOwner
      ? null
      : me.isBuildingOwner
          ? apts.where((a) => a.buildingId != null && me.buildingIds.contains(a.buildingId)).map((a) => a.id).toSet()
          : <String>{};
  return all.where((u) {
    if (u.id == me.id || !u.active || u.isDemo != me.isDemo) return false;
    if (ownerAptIds == null) return true;
    if (me.isBuildingOwner) return ownerAptIds.contains(u.apartmentId) || u.buildingIds.any(me.buildingIds.contains);
    if (me.apartmentId != null && u.apartmentId == me.apartmentId) return true;
    if (myApt?.managerId == u.id) return true;
    if (myApt?.buildingId != null && u.role == UserRole.buildingOwner && u.buildingIds.contains(myApt!.buildingId)) return true;
    return false;
  }).toList()
    ..sort((a, b) => a.displayName.compareTo(b.displayName));
}

/// Chats tab: stories on top, then every chat I'm in.
class ChatsPage extends StatefulWidget {
  final bool embedded;
  const ChatsPage({super.key, this.embedded = false});

  @override
  State<ChatsPage> createState() => _ChatsPageState();
}

class _ChatsPageState extends State<ChatsPage> {
  Stream<List<Chat>>? _chats;
  String? _uid;
  String _q = '';
  String _f = 'all'; // all | unread | groups | direct

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final me = context.read<SessionCubit>().state.user;
    if (me != null && me.id != _uid) {
      _uid = me.id;
      _chats = _repo.watchMine(me.id);
      _syncAptChat(me);
    }
  }

  /// Keeps the apartment group in step with who lives there.
  Future<void> _syncAptChat(AppUser me) async {
    final aptId = me.apartmentId;
    if (aptId == null) return;
    try {
      final apt = await const PlacesRepo().getApartment(aptId);
      if (apt == null || !apt.chatEnabled) return;
      final people = await const UsersRepo().watchApartment(aptId).first;
      await _repo.syncApartmentChat(aptId: aptId, aptName: apt.name, people: people, managerId: apt.managerId);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final me = context.select((SessionCubit c) => c.state.user);
    if (me == null || _chats == null) return const LoadingView();
    final body = StreamBuilder<List<Chat>>(
      stream: _chats,
      builder: (context, snap) {
        final all = snap.data ?? const <Chat>[];
        final q = Arabic.normalize(_q);
        final list = all.where((c) {
          if (_f == 'unread' && !c.unreadFor(me.id)) return false;
          if (_f == 'groups' && c.isDirect) return false;
          if (_f == 'direct' && !c.isDirect) return false;
          return q.isEmpty || Arabic.normalize('${c.titleFor(me.id)} ${c.lastText}').contains(q);
        }).toList();
        return ListView(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
          children: [
            Constrained(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (me.apartmentId != null) StoriesBar(me: me, aptId: me.apartmentId!, rooms: all.where((c) => c.type == 'room').toList()),
                  const Gap(6),
                  TextField(
                    decoration: InputDecoration(prefixIcon: const Icon(Icons.search_rounded), hintText: context.t('chat_search')),
                    onChanged: (v) => setState(() => _q = v),
                  ),
                  const Gap(6),
                  ChoiceRow<String>(
                    values: const ['all', 'unread', 'groups', 'direct'],
                    selected: _f,
                    label: (v) => context.t('chat_f_$v'),
                    onChanged: (v) => setState(() => _f = v),
                  ),
                  const Gap(6),
                  if (snap.connectionState == ConnectionState.waiting && all.isEmpty) const LoadingView(),
                  if (snap.hasData && list.isEmpty)
                    EmptyState(icon: Icons.forum_outlined, title: context.t('chat_none'), message: context.t('chat_none_hint')),
                  for (final c in list) _ChatTile(chat: c, me: me),
                ],
              ),
            ),
          ],
        );
      },
    );
    final fab = FloatingActionButton.extended(
      heroTag: 'new_chat',
      icon: const Icon(Icons.add_comment_rounded),
      label: Text(context.t('chat_new')),
      onPressed: () => showNewChatSheet(context, me),
    );
    if (widget.embedded) return Scaffold(floatingActionButton: fab, body: body);
    return Scaffold(appBar: AppBar(title: Text(context.t('chats'))), floatingActionButton: fab, body: body);
  }
}

class _ChatTile extends StatelessWidget {
  final Chat chat;
  final AppUser me;
  const _ChatTile({required this.chat, required this.me});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final unread = chat.unreadFor(me.id);
    final title = chat.titleFor(me.id).isEmpty ? context.t('chat_untitled') : chat.titleFor(me.id);
    return Card(
      margin: const EdgeInsets.only(bottom: 6),
      child: ListTile(
        leading: chat.isApt
            ? CircleAvatar(backgroundColor: cs.primary, child: Icon(Icons.home_rounded, color: cs.onPrimary))
            : chat.isDirect
                ? Avatar(text: title.characters.first, size: 40)
                : CircleAvatar(
                    backgroundColor: chat.color == null ? cs.tertiary : Color(chat.color!),
                    child: const Icon(Icons.groups_rounded, color: Colors.white),
                  ),
        title: Text(title, style: TextStyle(fontWeight: unread ? FontWeight.w800 : FontWeight.w600)),
        subtitle: Text(
          chat.lastText.isEmpty ? context.t(chat.isApt ? 'chat_apt_hint' : 'chat_say_hi') : chat.lastText,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (chat.lastAt != null) Text(Dates.relative(chat.lastAt, ar: context.isAr), style: const TextStyle(fontSize: 11)),
            if (unread) ...[const Gap(4), CircleAvatar(radius: 5, backgroundColor: cs.primary)],
          ],
        ),
        onTap: () => context.open('/chat/${chat.id}'),
      ),
    );
  }
}

/// Unread chats count, for the tab badge.
class ChatUnreadBadge extends StatelessWidget {
  static final Map<String, Stream<List<Chat>>> _streams = {};
  final Widget child;
  const ChatUnreadBadge({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final me = context.select((SessionCubit c) => c.state.user);
    if (me == null) return child;
    return StreamBuilder<List<Chat>>(
      stream: _streams.putIfAbsent(me.id, () => _repo.watchMine(me.id).asBroadcastStream()),
      builder: (context, s) {
        final n = (s.data ?? const <Chat>[]).where((c) => c.unreadFor(me.id)).length;
        return Badge(isLabelVisible: n > 0, label: Text('$n'), child: child);
      },
    );
  }
}

/// New chat: one person, or a room with several people.
Future<void> showNewChatSheet(BuildContext context, AppUser me) => showAppSheet<void>(context, _NewChat(me: me));

class _NewChat extends StatefulWidget {
  final AppUser me;
  const _NewChat({required this.me});

  @override
  State<_NewChat> createState() => _NewChatState();
}

class _NewChatState extends State<_NewChat> {
  late final _users = const UsersRepo().watchAll();
  late final _apts = const PlacesRepo().watchApartments();
  final _name = TextEditingController();
  final Set<String> _picked = {};
  bool _room = false;
  String _q = '';
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _open(AppUser u) async {
    final router = GoRouter.of(context);
    Navigator.pop(context);
    final id = await _repo.openDirect(widget.me, u);
    router.open('/chat/$id');
  }

  Future<void> _create() async {
    if (_picked.isEmpty || _name.text.trim().isEmpty) return;
    setState(() => _busy = true);
    final router = GoRouter.of(context);
    final id = await _repo.createRoom(widget.me, name: _name.text, members: _picked.toList());
    if (!mounted) return;
    Navigator.pop(context);
    router.open('/chat/$id');
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ChoiceRow<bool>(
          values: const [false, true],
          selected: _room,
          label: (v) => context.t(v ? 'chat_new_room' : 'chat_new_direct'),
          icon: (v) => v ? Icons.groups_rounded : Icons.person_rounded,
          onChanged: (v) => setState(() => _room = v),
        ),
        const Gap(8),
        if (_room)
          TextField(
            controller: _name,
            autofocus: true,
            decoration: InputDecoration(labelText: context.t('chat_room_name'), prefixIcon: const Icon(Icons.edit_rounded)),
            onChanged: (_) => setState(() {}),
          ),
        const Gap(6),
        TextField(
          decoration: InputDecoration(prefixIcon: const Icon(Icons.search_rounded), hintText: context.t('search_people')),
          onChanged: (v) => setState(() => _q = v),
        ),
        const Gap(6),
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.45),
          child: StreamBuilder<List<Apartment>>(
            stream: _apts,
            builder: (context, a) => StreamView<List<AppUser>>(
              stream: _users,
              builder: (context, all) {
                final q = Arabic.normalize(_q);
                final list = chatContacts(widget.me, all, a.data ?? const [])
                    .where((u) => q.isEmpty || Arabic.normalize('${u.displayName} ${u.uniqueName}').contains(q))
                    .toList();
                if (list.isEmpty) return Padding(padding: const EdgeInsets.all(16), child: Text(context.t('no_people_found')));
                return ListView(
                  shrinkWrap: true,
                  children: [
                    for (final u in list)
                      _room
                          ? CheckboxListTile(
                              value: _picked.contains(u.id),
                              onChanged: (v) => setState(() => v == true ? _picked.add(u.id) : _picked.remove(u.id)),
                              secondary: Avatar(text: u.initials, color: u.avatarColor, userId: u.id, photoRev: u.photoRev, size: 36),
                              title: Text(u.displayName),
                              subtitle: Text(Labels.role(context, u.role)),
                            )
                          : ListTile(
                              leading: Avatar(text: u.initials, color: u.avatarColor, userId: u.id, photoRev: u.photoRev, size: 36),
                              title: Text(u.displayName),
                              subtitle: Text(Labels.role(context, u.role)),
                              onTap: () => _open(u),
                            ),
                  ],
                );
              },
            ),
          ),
        ),
        if (_room) ...[
          const Gap(8),
          FilledButton.icon(
            icon: const Icon(Icons.group_add_rounded),
            label: Text(context.tf('chat_create_room', {'n': _picked.length})),
            onPressed: _busy || _picked.isEmpty || _name.text.trim().isEmpty ? null : _create,
          ),
        ],
      ],
    ),
  );
}

/// One conversation.
class ChatRoomPage extends StatefulWidget {
  final String chatId;
  const ChatRoomPage({super.key, required this.chatId});

  @override
  State<ChatRoomPage> createState() => _ChatRoomPageState();
}

class _ChatRoomPageState extends State<ChatRoomPage> {
  late final _chat = _repo.watch(widget.chatId);
  late final _msgs = _repo.messages(widget.chatId);
  final _text = TextEditingController();
  final _focus = FocusNode();
  final _rec = VoiceRecorder();
  Timer? _tick;
  bool _panel = false; // emoji / stickers
  bool _stickers = false;
  bool _sending = false;
  ChatMessage? _reply;
  int _lastCount = -1;

  @override
  void dispose() {
    _tick?.cancel();
    _rec.dispose();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  AppUser get _me => context.read<SessionCubit>().state.user!;

  void _markRead() => _repo.markRead(widget.chatId, _me.id).catchError((_) {});

  Future<void> _sendText() async {
    final t = _text.text.trim();
    if (t.isEmpty) return;
    _text.clear();
    final reply = _reply;
    setState(() => _reply = null);
    await _repo.send(widget.chatId, _me, text: t, preview: '${_me.displayName}: $t', replyToText: reply == null ? null : _replyLabel(reply));
  }

  String _replyLabel(ChatMessage m) => '${m.fromName}: ${m.text.isNotEmpty ? m.text : context.t('chat_kind_${m.type}')}';

  Future<void> _sendSticker(String s) async {
    setState(() => _panel = false);
    await _repo.send(widget.chatId, _me, type: 'sticker', text: s, preview: '${_me.displayName}: $s');
  }

  Future<void> _attach() async {
    final f = await pickPhoto(context);
    if (f == null || !mounted) return;
    setState(() => _sending = true);
    try {
      final id = await const AttachmentsRepo().upload(ownerPath: 'chats/${widget.chatId}', bytes: f.bytes, name: f.name, mime: f.mime, by: _me);
      final image = f.mime.startsWith('image/');
      if (!mounted) return;
      await _repo.send(
        widget.chatId,
        _me,
        type: image ? 'image' : 'file',
        attachmentId: id,
        fileName: f.name,
        mime: f.mime,
        text: _text.text.trim(),
        preview: '${_me.displayName}: ${context.t(image ? 'chat_kind_image' : 'chat_kind_file')}',
      );
      _text.clear();
    } on FileTooLarge {
      if (mounted) showSnack(context, context.t('err_file_big'), error: true);
    } catch (_) {
      if (mounted) showSnack(context, context.t('err_generic'), error: true);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _toggleRecord() async {
    if (_rec.recording) {
      _tick?.cancel();
      final r = await _rec.stop();
      setState(() {});
      if (r == null || !mounted) return;
      setState(() => _sending = true);
      try {
        final id = await const AttachmentsRepo().upload(
          ownerPath: 'chats/${widget.chatId}',
          bytes: r.$1,
          name: 'voice_${DateTime.now().millisecondsSinceEpoch}.wav',
          mime: 'audio/wav',
          by: _me,
        );
        if (!mounted) return;
        await _repo.send(widget.chatId, _me, type: 'voice', attachmentId: id, mime: 'audio/wav', durationMs: r.$2, preview: '${_me.displayName}: 🎤 ${context.t('chat_kind_voice')}');
      } catch (_) {
        if (mounted) showSnack(context, context.t('err_generic'), error: true);
      } finally {
        if (mounted) setState(() => _sending = false);
      }
      return;
    }
    final ok = await _rec.start(onLimit: _toggleRecord);
    if (!ok) {
      if (mounted) showSnack(context, context.t('mic_denied'), error: true);
      return;
    }
    _tick = Timer.periodic(const Duration(milliseconds: 250), (_) => mounted ? setState(() {}) : null);
    setState(() {});
  }

  Future<void> _msgMenu(ChatMessage m, Chat chat) async {
    final mine = m.fromId == _me.id;
    final seen = chat.seenCount(m.createdAt, m.fromId);
    final a = await showAppSheet<String>(
      context,
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (m.createdAt != null) ListTile(leading: const Icon(Icons.schedule_rounded), title: Text(Dates.dayTime(m.createdAt))),
          if (mine && !chat.isDirect)
            ListTile(leading: const Icon(Icons.done_all_rounded), title: Text(context.tf('chat_seen_by', {'n': seen, 'all': chat.members.length - 1}))),
          ListTile(leading: const Icon(Icons.reply_rounded), title: Text(context.t('chat_reply')), onTap: () => Navigator.pop(context, 'reply')),
          if (m.text.isNotEmpty)
            ListTile(leading: const Icon(Icons.copy_rounded), title: Text(context.t('copy')), onTap: () => Navigator.pop(context, 'copy')),
          if (mine)
            ListTile(
              leading: Icon(Icons.delete_outline_rounded, color: Theme.of(context).colorScheme.error),
              title: Text(context.t('chat_delete_msg')),
              onTap: () => Navigator.pop(context, 'delete'),
            ),
        ],
      ),
    );
    if (!mounted) return;
    switch (a) {
      case 'reply':
        setState(() => _reply = m);
        _focus.requestFocus();
      case 'copy':
        await Launch.copy(m.text);
        if (mounted) showSnack(context, context.t('copied'));
      case 'delete':
        await _repo.deleteMessage(widget.chatId, m.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = context.select((SessionCubit c) => c.state.user);
    if (me == null) return const Scaffold(body: LoadingView());
    return StreamBuilder<Chat?>(
      stream: _chat,
      builder: (context, cs) {
        final chat = cs.data;
        if (cs.connectionState == ConnectionState.waiting) return const Scaffold(body: LoadingView());
        if (chat == null || !chat.members.contains(me.id)) {
          return Scaffold(appBar: AppBar(), body: EmptyState(icon: Icons.lock_rounded, title: context.t('no_access')));
        }
        final title = chat.titleFor(me.id).isEmpty ? context.t('chat_untitled') : chat.titleFor(me.id);
        return Scaffold(
          appBar: AppBar(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title),
                if (!chat.isDirect)
                  Text(context.tf('chat_members_n', {'n': chat.members.length}), style: const TextStyle(fontSize: 12)),
              ],
            ),
            actions: [
              if (!chat.isDirect)
                IconButton(
                  tooltip: context.t('chat_info'),
                  icon: const Icon(Icons.info_outline_rounded),
                  onPressed: () => showChatInfo(context, chat, me),
                ),
            ],
          ),
          body: Column(
            children: [
              Expanded(
                child: StreamBuilder<List<ChatMessage>>(
                  stream: _msgs,
                  builder: (context, s) {
                    final list = s.data ?? const <ChatMessage>[];
                    if (list.length != _lastCount) {
                      _lastCount = list.length;
                      WidgetsBinding.instance.addPostFrameCallback((_) => _markRead());
                    }
                    if (s.hasData && list.isEmpty) {
                      return EmptyState(icon: Icons.waving_hand_rounded, title: context.t('chat_say_hi'));
                    }
                    return ListView.builder(
                      reverse: true,
                      padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
                      itemCount: list.length,
                      itemBuilder: (context, i) {
                        final m = list[i];
                        final next = i + 1 < list.length ? list[i + 1] : null; // older
                        final newDay = next == null || !_sameDay(next.createdAt, m.createdAt);
                        return Column(
                          children: [
                            if (newDay) _DayChip(m.createdAt),
                            _Bubble(
                              m: m,
                              chat: chat,
                              mine: m.fromId == me.id,
                              showName: !chat.isDirect && m.fromId != me.id && (next == null || next.fromId != m.fromId || newDay),
                              onMenu: () => _msgMenu(m, chat),
                            ),
                          ],
                        );
                      },
                    );
                  },
                ),
              ),
              if (_reply != null)
                Material(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  child: ListTile(
                    dense: true,
                    leading: const Icon(Icons.reply_rounded),
                    title: Text(_replyLabel(_reply!), maxLines: 1, overflow: TextOverflow.ellipsis),
                    trailing: IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => setState(() => _reply = null)),
                  ),
                ),
              ValueListenableBuilder<BillItem?>(
                valueListenable: SubShareService.lock,
                builder: (context, late, _) {
                  final mgr = context.read<SessionCubit>().state.apartment?.managerId;
                  final withManager = chat.isDirect && mgr != null && chat.members.contains(mgr);
                  if (late == null || withManager) return _composer(context);
                  return SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(context.t('share_lock_chat'), textAlign: TextAlign.center,
                          style: TextStyle(color: Theme.of(context).colorScheme.error)),
                    ),
                  );
                },
              ),
              if (_panel) _emojiPanel(context),
            ],
          ),
        );
      },
    );
  }

  static bool _sameDay(DateTime? a, DateTime? b) =>
      a != null && b != null && a.year == b.year && a.month == b.month && a.day == b.day;

  Widget _composer(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (_rec.recording) {
      final e = _rec.elapsed;
      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
          child: Row(
            children: [
              IconButton(
                tooltip: context.t('cancel'),
                icon: Icon(Icons.delete_outline_rounded, color: cs.error),
                onPressed: () async {
                  _tick?.cancel();
                  await _rec.cancel();
                  if (mounted) setState(() {});
                },
              ),
              Icon(Icons.fiber_manual_record_rounded, color: cs.error),
              const Gap(6),
              Text('${e.inMinutes}:${(e.inSeconds % 60).toString().padLeft(2, '0')} / 1:00'),
              const Spacer(),
              FilledButton.icon(onPressed: _toggleRecord, icon: const Icon(Icons.send_rounded), label: Text(context.t('send'))),
            ],
          ),
        ),
      );
    }
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 4, 6, 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            IconButton(
              tooltip: context.t('chat_emoji'),
              icon: Icon(_panel ? Icons.keyboard_rounded : Icons.emoji_emotions_outlined),
              onPressed: () => setState(() => _panel = !_panel),
            ),
            IconButton(
              tooltip: context.t('attach'),
              icon: _sending
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.attach_file_rounded),
              onPressed: _sending ? null : _attach,
            ),
            Expanded(
              child: CallbackShortcuts(
                bindings: {const SingleActivator(LogicalKeyboardKey.enter): _sendText},
                child: TextField(
                  controller: _text,
                  focusNode: _focus,
                  minLines: 1,
                  maxLines: 5,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _sendText(),
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: context.t('chat_type'),
                    isDense: true,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(24)),
                  ),
                ),
              ),
            ),
            const Gap(4),
            _text.text.trim().isEmpty
                ? IconButton.filled(tooltip: context.t('chat_kind_voice'), icon: const Icon(Icons.mic_rounded), onPressed: _sending ? null : _toggleRecord)
                : IconButton.filled(tooltip: context.t('send'), icon: const Icon(Icons.send_rounded), onPressed: _sendText),
          ],
        ),
      ),
    );
  }

  Widget _emojiPanel(BuildContext context) => SizedBox(
    height: 240,
    child: Column(
      children: [
        Row(
          children: [
            TextButton(onPressed: () => setState(() => _stickers = false), child: Text(context.t('chat_emoji'))),
            TextButton(onPressed: () => setState(() => _stickers = true), child: Text(context.t('chat_stickers'))),
          ],
        ),
        Expanded(
          child: GridView.count(
            crossAxisCount: _stickers ? 4 : 8,
            padding: const EdgeInsets.all(6),
            children: [
              for (final e in _stickers ? ChatEmoji.stickers : ChatEmoji.emojis)
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () {
                    if (_stickers) {
                      _sendSticker(e);
                    } else {
                      final sel = _text.selection;
                      final t = _text.text;
                      final at = sel.isValid ? sel.start : t.length;
                      _text.text = t.substring(0, at) + e + t.substring(sel.isValid ? sel.end : t.length);
                      _text.selection = TextSelection.collapsed(offset: at + e.length);
                      setState(() {});
                    }
                  },
                  child: Center(child: Text(e, style: TextStyle(fontSize: _stickers ? 44 : 26))),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _DayChip extends StatelessWidget {
  final DateTime? d;
  const _DayChip(this.d);
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(12)),
        child: Text(Dates.day(d), style: const TextStyle(fontSize: 11.5)),
      ),
    ),
  );
}

class _Bubble extends StatelessWidget {
  final ChatMessage m;
  final Chat chat;
  final bool mine;
  final bool showName;
  final VoidCallback onMenu;
  const _Bubble({required this.m, required this.chat, required this.mine, required this.showName, required this.onMenu});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final bg = mine ? cs.primaryContainer : cs.surfaceContainerHighest;
    final time = m.createdAt == null ? '' : '${m.createdAt!.hour.toString().padLeft(2, '0')}:${m.createdAt!.minute.toString().padLeft(2, '0')}';
    final seen = chat.seenCount(m.createdAt, m.fromId);
    final allSeen = seen >= chat.members.length - 1;
    Widget content;
    if (m.deleted) {
      content = Text(context.t('chat_deleted'), style: TextStyle(fontStyle: FontStyle.italic, color: cs.outline));
    } else {
      content = switch (m.type) {
        'sticker' => Text(m.text, style: const TextStyle(fontSize: 64)),
        'image' when m.attachmentId != null => GestureDetector(
          onTap: () => showDialog<void>(
            context: context,
            builder: (_) => Dialog(child: InteractiveViewer(child: ChatImage(attachmentId: m.attachmentId!, fit: BoxFit.contain))),
          ),
          child: ClipRRect(borderRadius: BorderRadius.circular(10), child: ChatImage(attachmentId: m.attachmentId!, width: 220, height: 220)),
        ),
        'voice' when m.attachmentId != null => VoicePlayer(load: () => ChatMedia.bytes(m.attachmentId!), durationMs: m.durationMs, color: cs.primary),
        'file' when m.attachmentId != null => InkWell(
          onTap: () => openAttachmentById(context, m.attachmentId!),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [const Icon(Icons.insert_drive_file_rounded), const Gap(6), Flexible(child: Text(m.fileName))],
          ),
        ),
        _ => SelectableText(m.text),
      };
    }
    return Align(
      alignment: mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
      child: GestureDetector(
        onLongPress: onMenu,
        onSecondaryTap: onMenu,
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 2),
          padding: m.type == 'sticker' && !m.deleted ? const EdgeInsets.all(2) : const EdgeInsets.fromLTRB(10, 6, 10, 4),
          constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.78),
          decoration: m.type == 'sticker' && !m.deleted ? null : BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showName) Text(m.fromName, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: cs.primary)),
              if (m.replyToText != null)
                Container(
                  margin: const EdgeInsets.only(bottom: 4),
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    border: BorderDirectional(start: BorderSide(color: cs.primary, width: 3)),
                    color: cs.surface.withValues(alpha: 0.5),
                  ),
                  child: Text(m.replyToText!, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
                ),
              content,
              if (m.type != 'text' && m.type != 'sticker' && m.text.isNotEmpty && !m.deleted) Padding(padding: const EdgeInsets.only(top: 4), child: Text(m.text)),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(time, style: TextStyle(fontSize: 10.5, color: cs.outline)),
                  if (mine) ...[
                    const Gap(4),
                    Icon(seen > 0 ? Icons.done_all_rounded : Icons.done_rounded, size: 14, color: allSeen ? Colors.blue : cs.outline),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Room / group info: members, rename, add / remove, leave, delete.
Future<void> showChatInfo(BuildContext context, Chat chat, AppUser me) =>
    showAppSheet<void>(context, _ChatInfo(chat: chat, me: me));

class _ChatInfo extends StatelessWidget {
  final Chat chat;
  final AppUser me;
  const _ChatInfo({required this.chat, required this.me});

  bool get _admin => chat.admins.contains(me.id) || me.isPlatformOwner;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
    child: StreamView<List<AppUser>>(
      stream: const UsersRepo().watchAll(),
      builder: (context, all) {
        final members = all.where((u) => chat.members.contains(u.id)).toList();
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(chat.name, style: Theme.of(context).textTheme.titleLarge),
            if (chat.isApt) Text(context.t('chat_apt_rule'), style: const TextStyle(fontSize: 12)),
            const Gap(8),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.4),
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final u in members)
                    ListTile(
                      leading: Avatar(text: u.initials, color: u.avatarColor, userId: u.id, photoRev: u.photoRev, size: 36),
                      title: Text(u.displayName),
                      subtitle: Text([
                        Labels.role(context, u.role),
                        if (chat.admins.contains(u.id)) context.t('chat_admin'),
                        if (chat.readAt[u.id] != null) '${context.t('chat_last_seen')} ${Dates.relative(chat.readAt[u.id], ar: context.isAr)}',
                      ].join(' · ')),
                      trailing: _admin && chat.type == 'room' && u.id != me.id
                          ? IconButton(
                              tooltip: context.t('remove'),
                              icon: const Icon(Icons.person_remove_rounded),
                              onPressed: () => _repo.updateRoom(chat.id, members: chat.members.where((x) => x != u.id).toList()),
                            )
                          : null,
                    ),
                ],
              ),
            ),
            if (chat.type == 'room') ...[
              if (_admin) ...[
                OutlinedButton.icon(
                  icon: const Icon(Icons.edit_rounded),
                  label: Text(context.t('chat_rename')),
                  onPressed: () async {
                    final n = await promptText(context, title: context.t('chat_rename'), initial: chat.name);
                    if (n != null && n.trim().isNotEmpty) await _repo.updateRoom(chat.id, name: n.trim());
                  },
                ),
                const Gap(6),
                OutlinedButton.icon(
                  icon: const Icon(Icons.person_add_rounded),
                  label: Text(context.t('chat_add_people')),
                  onPressed: () async {
                    final apts = await const PlacesRepo().watchApartments().first;
                    if (!context.mounted) return;
                    final options = chatContacts(me, all, apts).where((u) => !chat.members.contains(u.id)).toList();
                    final pick = await showAppSheet<AppUser>(
                      context,
                      ListView(
                        shrinkWrap: true,
                        children: [
                          for (final u in options)
                            ListTile(title: Text(u.displayName), subtitle: Text(Labels.role(context, u.role)), onTap: () => Navigator.pop(context, u)),
                        ],
                      ),
                    );
                    if (pick != null) await _repo.updateRoom(chat.id, members: [...chat.members, pick.id]);
                  },
                ),
                const Gap(6),
              ],
              TextButton.icon(
                icon: const Icon(Icons.logout_rounded),
                label: Text(context.t('chat_leave')),
                onPressed: () async {
                  final router = GoRouter.of(context);
                  if (!await confirm(context, title: context.t('chat_leave_q'))) return;
                  await _repo.leave(chat.id, me.id);
                  router.go('/');
                },
              ),
              if (_admin)
                TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
                  icon: const Icon(Icons.delete_forever_rounded),
                  label: Text(context.t('chat_delete_room')),
                  onPressed: () async {
                    final router = GoRouter.of(context);
                    if (!await confirm(context, title: context.t('chat_delete_room_q'), danger: true)) return;
                    await _repo.deleteRoom(chat.id);
                    router.go('/');
                  },
                ),
            ],
          ],
        );
      },
    ),
  );
}
