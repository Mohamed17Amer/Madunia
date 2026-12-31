import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/l10n/l10n.dart';
import '../../core/models/apartment.dart';
import '../../core/models/app_user.dart';
import '../../core/models/chat.dart';
import '../../core/services/attachments_repo.dart';
import '../../core/services/chat_repo.dart';
import '../../core/services/places_repo.dart';
import '../../core/services/sub_share_service.dart';
import '../../core/session/perms.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/attachments.dart';
import '../../core/widgets/ui.dart';
import 'chat_media.dart';

const _repo = ChatRepo();

/// Row of stories for my apartment (and my rooms), like WhatsApp status.
/// The manager controls them: open / needs approval / off.
class StoriesBar extends StatefulWidget {
  final AppUser me;
  final String aptId;
  final List<Chat> rooms;
  const StoriesBar({super.key, required this.me, required this.aptId, required this.rooms});

  @override
  State<StoriesBar> createState() => _StoriesBarState();
}

class _StoriesBarState extends State<StoriesBar> {
  late final _apt = const PlacesRepo().watchApartment(widget.aptId);
  late final _stories = _repo.stories(widget.aptId);

  @override
  Widget build(BuildContext context) => StreamBuilder<Apartment?>(
    stream: _apt,
    builder: (context, a) {
      final apt = a.data;
      if (apt == null || apt.storiesMode == 'off') return const SizedBox.shrink();
      final moderator = Perms.can(widget.me, apt, AppPerm.stories);
      final roomIds = widget.rooms.map((r) => r.id).toSet();
      return StreamBuilder<List<Story>>(
        stream: _stories,
        builder: (context, s) {
          final all = (s.data ?? const <Story>[])
              .where((x) => x.chatId == null || roomIds.contains(x.chatId))
              .toList();
          final live = all.where((x) => x.live).toList();
          final pending = all.where((x) => x.status == 'pending').toList();
          // group by person
          final byPerson = <String, List<Story>>{};
          for (final x in live) {
            byPerson.putIfAbsent(x.byId, () => []).add(x);
          }
          return SizedBox(
            height: 96,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                _Circle(
                  label: context.t('story_add'),
                  icon: Icons.add_rounded,
                  onTap: () => showStoryComposer(context, me: widget.me, apt: apt, rooms: widget.rooms),
                ),
                if (moderator && pending.isNotEmpty)
                  _Circle(
                    label: context.tf('story_pending_n', {'n': pending.length}),
                    icon: Icons.pending_actions_rounded,
                    ring: Colors.orange,
                    onTap: () => _review(context, pending),
                  ),
                for (final e in byPerson.entries)
                  _Circle(
                    label: e.value.first.byName,
                    text: e.value.first.byName.characters.first,
                    ring: e.value.every((x) => x.viewers.contains(widget.me.id)) ? Colors.grey : Theme.of(context).colorScheme.primary,
                    onTap: () => _view(context, e.value, apt),
                  ),
              ],
            ),
          );
        },
      );
    },
  );

  void _view(BuildContext context, List<Story> list, Apartment apt) => Navigator.of(context).push(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => _StoryViewer(stories: list, me: widget.me, canDelete: Perms.can(widget.me, apt, AppPerm.stories)),
    ),
  );

  Future<void> _review(BuildContext context, List<Story> pending) => showAppSheet<void>(
    context,
    Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(context.t('story_review'), style: Theme.of(context).textTheme.titleLarge),
          for (final x in pending)
            Card(
              child: ListTile(
                leading: x.attachmentId == null
                    ? CircleAvatar(backgroundColor: Color(x.color), child: const Icon(Icons.text_fields_rounded, color: Colors.white))
                    : ClipRRect(borderRadius: BorderRadius.circular(8), child: ChatImage(attachmentId: x.attachmentId!, width: 48, height: 48)),
                title: Text(x.byName),
                subtitle: Text(x.text, maxLines: 2),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: context.t('approve'),
                      icon: const Icon(Icons.check_circle_rounded, color: Colors.green),
                      onPressed: () {
                        _repo.setStoryStatus(x.id, 'approved');
                        Navigator.pop(context);
                      },
                    ),
                    IconButton(
                      tooltip: context.t('reject'),
                      icon: const Icon(Icons.cancel_rounded, color: Colors.red),
                      onPressed: () {
                        _repo.setStoryStatus(x.id, 'rejected');
                        Navigator.pop(context);
                      },
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class _Circle extends StatelessWidget {
  final String label;
  final IconData? icon;
  final String? text;
  final Color? ring;
  final VoidCallback onTap;
  const _Circle({required this.label, required this.onTap, this.icon, this.text, this.ring});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        width: 76,
        child: Column(
          children: [
            const Gap(4),
            Container(
              padding: const EdgeInsets.all(2.5),
              decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: ring ?? cs.outlineVariant, width: 2.5)),
              child: CircleAvatar(
                radius: 26,
                backgroundColor: cs.primaryContainer,
                child: icon != null ? Icon(icon) : Text(text ?? '?', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
              ),
            ),
            const Gap(4),
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5)),
          ],
        ),
      ),
    );
  }
}

Future<void> showStoryComposer(BuildContext context, {required AppUser me, required Apartment apt, required List<Chat> rooms}) =>
    showAppSheet<void>(context, _Composer(me: me, apt: apt, rooms: rooms));

class _Composer extends StatefulWidget {
  final AppUser me;
  final Apartment apt;
  final List<Chat> rooms;
  const _Composer({required this.me, required this.apt, required this.rooms});

  @override
  State<_Composer> createState() => _ComposerState();
}

class _ComposerState extends State<_Composer> {
  final _text = TextEditingController();
  int _color = ItemPalette.colors.first.toARGB32();
  PickedFile? _photo;
  String? _room; // null = whole apartment
  bool _busy = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  bool get _needsApproval => widget.apt.storiesMode == 'approval' && !Perms.can(widget.me, widget.apt, AppPerm.stories);

  Future<void> _post() async {
    if (_text.text.trim().isEmpty && _photo == null) return;
    if (SubShareService.locked) {
      showSnack(context, context.t('share_lock_action'), error: true);
      return;
    }
    setState(() => _busy = true);
    try {
      String? att;
      if (_photo != null) {
        att = await const AttachmentsRepo().upload(
          ownerPath: 'stories/${widget.apt.id}',
          bytes: _photo!.bytes,
          name: _photo!.name,
          mime: _photo!.mime,
          by: widget.me,
        );
      }
      await _repo.addStory(
        me: widget.me,
        aptId: widget.apt.id,
        chatId: _room,
        text: _text.text.trim(),
        color: _color,
        attachmentId: att,
        needsApproval: _needsApproval,
      );
      if (!mounted) return;
      final msg = context.t(_needsApproval ? 'story_sent_for_approval' : 'story_posted');
      Navigator.pop(context);
      showSnack(context, msg);
    } catch (_) {
      if (mounted) showSnack(context, context.t('err_generic'), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(context.t('story_add'), style: Theme.of(context).textTheme.titleLarge),
        if (_needsApproval) Text(context.t('story_needs_approval'), style: const TextStyle(fontSize: 12)),
        const Gap(10),
        Container(
          height: 160,
          alignment: Alignment.center,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: Color(_color), borderRadius: BorderRadius.circular(16)),
          child: _photo != null
              ? Image.memory(_photo!.bytes, fit: BoxFit.contain)
              : TextField(
                  controller: _text,
                  autofocus: true,
                  maxLines: 4,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700),
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    filled: false,
                    hintText: context.t('story_text_hint'),
                    hintStyle: const TextStyle(color: Colors.white70),
                  ),
                ),
        ),
        if (_photo != null) ...[
          const Gap(6),
          TextField(controller: _text, decoration: InputDecoration(labelText: context.t('story_caption'))),
        ],
        const Gap(8),
        Wrap(
          spacing: 6,
          children: [
            for (final c in ItemPalette.colors.take(8))
              GestureDetector(
                onTap: () => setState(() => _color = c.toARGB32()),
                child: CircleAvatar(
                  radius: 14,
                  backgroundColor: c,
                  child: _color == c.toARGB32() ? const Icon(Icons.check, size: 16, color: Colors.white) : null,
                ),
              ),
            ActionChip(
              avatar: const Icon(Icons.image_rounded, size: 18),
              label: Text(context.t(_photo == null ? 'story_photo' : 'story_remove_photo')),
              onPressed: () async {
                if (_photo != null) {
                  setState(() => _photo = null);
                  return;
                }
                final f = await pickPhoto(context);
                if (f != null && f.mime.startsWith('image/')) setState(() => _photo = f);
              },
            ),
          ],
        ),
        if (widget.rooms.isNotEmpty) ...[
          const Gap(8),
          Wrap(
            spacing: 6,
            children: [
              ChoiceChip(label: Text(context.t('story_to_apt')), selected: _room == null, onSelected: (_) => setState(() => _room = null)),
              for (final r in widget.rooms)
                ChoiceChip(label: Text(r.name), selected: _room == r.id, onSelected: (_) => setState(() => _room = r.id)),
            ],
          ),
        ],
        const Gap(12),
        FilledButton.icon(
          icon: const Icon(Icons.send_rounded),
          label: Text(context.t(_needsApproval ? 'story_send_approval' : 'story_post')),
          onPressed: _busy ? null : _post,
        ),
      ],
    ),
  );
}

class _StoryViewer extends StatefulWidget {
  final List<Story> stories;
  final AppUser me;
  final bool canDelete;
  const _StoryViewer({required this.stories, required this.me, required this.canDelete});

  @override
  State<_StoryViewer> createState() => _StoryViewerState();
}

class _StoryViewerState extends State<_StoryViewer> {
  int _i = 0;
  Timer? _t;
  double _p = 0;

  @override
  void initState() {
    super.initState();
    _start();
  }

  void _start() {
    _t?.cancel();
    _p = 0;
    final x = widget.stories[_i];
    if (!x.viewers.contains(widget.me.id)) _repo.viewStory(x.id, widget.me.id).catchError((_) {});
    _t = Timer.periodic(const Duration(milliseconds: 50), (_) {
      if (!mounted) return;
      setState(() => _p += 50 / 6000);
      if (_p >= 1) _next();
    });
  }

  void _next() {
    if (_i + 1 >= widget.stories.length) {
      _t?.cancel();
      Navigator.pop(context);
      return;
    }
    setState(() => _i++);
    _start();
  }

  void _prev() {
    if (_i == 0) return;
    setState(() => _i--);
    _start();
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final x = widget.stories[_i];
    final mine = x.byId == widget.me.id;
    return Scaffold(
      backgroundColor: x.attachmentId == null ? Color(x.color) : Colors.black,
      body: SafeArea(
        child: GestureDetector(
          onTapUp: (d) {
            final w = MediaQuery.sizeOf(context).width;
            final rtl = Directionality.of(context) == TextDirection.rtl;
            final forward = rtl ? d.localPosition.dx < w / 2 : d.localPosition.dx > w / 2;
            forward ? _next() : _prev();
          },
          child: Stack(
            children: [
              Positioned.fill(
                child: Center(
                  child: x.attachmentId != null
                      ? ChatImage(attachmentId: x.attachmentId!, fit: BoxFit.contain)
                      : Padding(
                          padding: const EdgeInsets.all(28),
                          child: Text(x.text, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800)),
                        ),
                ),
              ),
              Positioned(
                top: 8,
                left: 8,
                right: 8,
                child: Column(
                  children: [
                    Row(
                      children: [
                        for (var k = 0; k < widget.stories.length; k++)
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 2),
                              child: LinearProgressIndicator(
                                value: k < _i ? 1 : (k == _i ? _p : 0),
                                minHeight: 3,
                                color: Colors.white,
                                backgroundColor: Colors.white24,
                              ),
                            ),
                          ),
                      ],
                    ),
                    Row(
                      children: [
                        Expanded(child: Text(x.byName, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700))),
                        if (mine) Text('👁 ${x.viewers.where((v) => v != widget.me.id).length}', style: const TextStyle(color: Colors.white)),
                        if (mine || widget.canDelete)
                          IconButton(
                            icon: const Icon(Icons.delete_outline_rounded, color: Colors.white),
                            onPressed: () async {
                              await _repo.deleteStory(x.id);
                              if (context.mounted) Navigator.pop(context);
                            },
                          ),
                        IconButton(icon: const Icon(Icons.close_rounded, color: Colors.white), onPressed: () => Navigator.pop(context)),
                      ],
                    ),
                  ],
                ),
              ),
              if (x.attachmentId != null && x.text.isNotEmpty)
                Positioned(
                  bottom: 24,
                  left: 16,
                  right: 16,
                  child: Text(x.text, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 18, shadows: [Shadow(blurRadius: 6)])),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
