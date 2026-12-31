import 'dart:async';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/l10n/l10n.dart';
import '../../core/models/app_user.dart';
import '../../core/models/greeting.dart';
import '../../core/services/attachments_repo.dart';
import '../../core/services/greetings_repo.dart';
import '../../core/session/prefs.dart';
import '../../core/session/session_cubit.dart';
import '../../core/utils/dates.dart';
import '../../core/widgets/attachments.dart';
import '../../core/widgets/ui.dart';

const _repo = GreetingsRepo();

(Color, Color) seasonColors(String s) => switch (s) {
      'ramadan' || 'hijri' => (const Color(0xFF1B2A6B), const Color(0xFFC9A227)),
      'eid_fitr' => (const Color(0xFF0E7C66), const Color(0xFFF2C14E)),
      'eid_adha' => (const Color(0xFF7A3E12), const Color(0xFFF2C14E)),
      'new_year' => (const Color(0xFF3A0CA3), const Color(0xFFF72585)),
      'mawlid' => (const Color(0xFF14532D), const Color(0xFFE9D8A6)),
      _ => (const Color(0xFF9D174D), const Color(0xFFFBCFE8)),
    };

// ================================================================ on open

/// Shows greetings that are live now and not seen yet on this device.
class GreetingGate {
  GreetingGate._();
  static bool _running = false;

  static Future<void> check(BuildContext context) async {
    if (_running) return;
    final st = context.read<SessionCubit>().state;
    final me = st.user;
    if (me == null) return;
    _running = true;
    try {
      final list = await _repo.watchFor(me.apartmentId).first.timeout(const Duration(seconds: 8));
      final now = DateTime.now();
      for (final g in list.where((g) => g.liveAt(now))) {
        if (await Prefs.greetingSeen(me.id, g.id)) continue;
        if (!context.mounted) return;
        await Prefs.setGreetingSeen(me.id, g.id);
        if (!context.mounted) return;
        await showGreeting(context, g);
      }
    } catch (_) {
      // offline / slow: try next time
    } finally {
      _running = false;
    }
  }
}

Future<void> showGreeting(BuildContext context, Greeting g) => showDialog<void>(
      context: context,
      builder: (_) => _GreetingDialog(g: g),
    );

class _GreetingDialog extends StatefulWidget {
  final Greeting g;
  const _GreetingDialog({required this.g});

  @override
  State<_GreetingDialog> createState() => _GreetingDialogState();
}

class _GreetingDialogState extends State<_GreetingDialog> {
  final _player = AudioPlayer();
  Uint8List? _image;
  Uint8List? _audio;
  bool _playing = false;
  StreamSubscription<void>? _done;

  @override
  void initState() {
    super.initState();
    _done = _player.onPlayerComplete.listen((_) => mounted ? setState(() => _playing = false) : null);
    _load();
  }

  Future<void> _load() async {
    try {
      final img = await _repo.file(widget.g.imageId);
      if (mounted && img != null) setState(() => _image = img);
      _audio = await _repo.file(widget.g.audioId);
      if (mounted && _audio != null) await _play(); // phones allow it; web may block until a tap
    } catch (_) {}
  }

  Future<void> _play() async {
    final a = _audio;
    if (a == null) return;
    try {
      if (_playing) {
        await _player.stop();
        setState(() => _playing = false);
        return;
      }
      await _player.play(BytesSource(a));
      if (mounted) setState(() => _playing = true);
    } catch (_) {
      if (mounted) setState(() => _playing = false);
    }
  }

  @override
  void dispose() {
    _done?.cancel();
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final g = widget.g;
    final (c1, c2) = seasonColors(g.season);
    return Dialog(
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: [c1, Color.lerp(c1, c2, .35)!], begin: Alignment.topCenter, end: Alignment.bottomCenter),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(seasonEmoji(g.season), style: const TextStyle(fontSize: 64)),
              const Gap(8),
              Text(g.title, textAlign: TextAlign.center,
                  style: TextStyle(color: c2, fontSize: 24, fontWeight: FontWeight.w800)),
              if (_image != null) ...[
                const Gap(12),
                ClipRRect(borderRadius: BorderRadius.circular(16), child: Image.memory(_image!, fit: BoxFit.cover)),
              ],
              const Gap(12),
              Text(g.message, textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 16, height: 1.6)),
              const Gap(8),
              if (g.createdByName.isNotEmpty)
                Text('— ${g.createdByName}', style: TextStyle(color: Colors.white.withValues(alpha: .75), fontSize: 13)),
              const Gap(16),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (g.audioId != null)
                    IconButton.filledTonal(
                      tooltip: context.t(_playing ? 'greet_stop' : 'greet_play'),
                      onPressed: _audio == null ? null : _play,
                      icon: Icon(_playing ? Icons.stop_rounded : Icons.music_note_rounded),
                    ),
                  const Gap(8),
                  FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: c2, foregroundColor: c1),
                    onPressed: () => Navigator.pop(context),
                    child: Text(context.t('greet_thanks')),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ================================================================ manage

/// Platform owner (aptId == null → everybody) or apartment manager.
class GreetingsPage extends StatelessWidget {
  final String? aptId;
  const GreetingsPage({super.key, this.aptId});

  @override
  Widget build(BuildContext context) {
    final me = context.select((SessionCubit c) => c.state.user);
    if (me == null) return const Scaffold(body: LoadingView());
    final allowed = aptId == null ? me.isPlatformOwner : (me.isPlatformOwner || me.isManager && me.apartmentId == aptId);
    return Scaffold(
      appBar: AppBar(title: Text(context.t(aptId == null ? 'greet_title_platform' : 'greet_title'))),
      floatingActionButton: allowed
          ? FloatingActionButton.extended(
              heroTag: 'new_greeting',
              icon: const Icon(Icons.celebration_rounded),
              label: Text(context.t('greet_new')),
              onPressed: () => _editor(context, me, aptId),
            )
          : null,
      body: !allowed
          ? EmptyState(icon: Icons.lock_rounded, title: context.t('no_access'))
          : StreamView<List<Greeting>>(
              stream: _repo.watchManaged(aptId: aptId),
              builder: (context, list) => list.isEmpty
                  ? EmptyState(icon: Icons.celebration_rounded, title: context.t('greet_empty'), message: context.t('greet_hint'))
                  : Constrained(
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
                        children: [
                          Text(context.t('greet_hint'), style: Theme.of(context).textTheme.bodySmall),
                          const Gap(8),
                          for (final g in list) _GreetingTile(g: g, me: me),
                        ],
                      ),
                    ),
            ),
    );
  }
}

class _GreetingTile extends StatelessWidget {
  final Greeting g;
  final AppUser me;
  const _GreetingTile({required this.g, required this.me});

  @override
  Widget build(BuildContext context) {
    final live = g.liveAt(DateTime.now());
    final (c1, _) = seasonColors(g.season);
    return Card(
      child: ListTile(
        leading: CircleAvatar(backgroundColor: c1, child: Text(seasonEmoji(g.season))),
        title: Text(g.title, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text('${Dates.day(g.startsAt)} ← ${Dates.day(g.endsAt)}\n${g.message}', maxLines: 3, overflow: TextOverflow.ellipsis),
        isThreeLine: true,
        onTap: () => showGreeting(context, g),
        trailing: PopupMenuButton<String>(
          onSelected: (v) async {
            switch (v) {
              case 'edit':
                await _editor(context, me, g.apartmentId, edit: g);
              case 'toggle':
                await _repo.setActive(g.id, !g.active);
              case 'delete':
                if (await confirm(context, title: context.t('greet_delete_q'), danger: true)) await _repo.delete(g.id);
            }
          },
          itemBuilder: (_) => [
            PopupMenuItem(value: 'edit', child: Text(context.t('edit'))),
            PopupMenuItem(value: 'toggle', child: Text(context.t(g.active ? 'greet_stop_show' : 'greet_resume'))),
            PopupMenuItem(value: 'delete', child: Text(context.t('delete'))),
          ],
          child: Pill(
            context.t(!g.active ? 'greet_off' : live ? 'greet_live' : 'greet_scheduled'),
            color: !g.active ? Colors.grey : live ? Colors.green : Colors.orange,
          ),
        ),
      ),
    );
  }
}

Future<void> _editor(BuildContext context, AppUser me, String? aptId, {Greeting? edit}) =>
    showAppSheet<void>(context, _Editor(me: me, aptId: aptId, edit: edit), scroll: true);

class _Editor extends StatefulWidget {
  final AppUser me;
  final String? aptId;
  final Greeting? edit;
  const _Editor({required this.me, required this.aptId, this.edit});

  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  late String _season = widget.edit?.season ?? 'ramadan';
  late final _title = TextEditingController(text: widget.edit?.title ?? '');
  late final _msg = TextEditingController(text: widget.edit?.message ?? '');
  late DateTime _from = widget.edit?.startsAt ?? DateUtils.dateOnly(DateTime.now());
  late DateTime _to = widget.edit?.endsAt ?? DateUtils.dateOnly(DateTime.now()).add(const Duration(days: 3, hours: 23, minutes: 59));
  late String? _imageId = widget.edit?.imageId;
  late String? _audioId = widget.edit?.audioId;
  String? _audioName;
  bool _push = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (widget.edit == null) _fill();
  }

  @override
  void dispose() {
    _title.dispose();
    _msg.dispose();
    super.dispose();
  }

  void _fill() {
    if (_season == 'custom') return;
    _title.text = context.t('greet_t_$_season');
    _msg.text = context.t('greet_m_$_season');
  }

  Future<void> _pickImage() async {
    final f = await pickPhoto(context);
    if (f == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final id = await const AttachmentsRepo().upload(ownerPath: 'greetings', bytes: f.bytes, name: f.name, mime: f.mime, by: widget.me);
      setState(() => _imageId = id);
    } on FileTooLarge {
      if (mounted) showSnack(context, context.t('err_file_big'), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickAudio() async {
    final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: const ['mp3', 'wav', 'm4a', 'ogg']);
    if (f == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final bytes = await f.readAsBytes();
      final ext = f.name.split('.').last.toLowerCase();
      final mime = switch (ext) { 'wav' => 'audio/wav', 'm4a' => 'audio/mp4', 'ogg' => 'audio/ogg', _ => 'audio/mpeg' };
      final id = await const AttachmentsRepo().upload(ownerPath: 'greetings', bytes: bytes, name: f.name, mime: mime, by: widget.me);
      setState(() {
        _audioId = id;
        _audioName = f.name;
      });
    } on FileTooLarge {
      if (mounted) showSnack(context, context.t('greet_audio_big'), error: true);
    } catch (_) {
      if (mounted) showSnack(context, context.t('err_generic'), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickDates() async {
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime.now().subtract(const Duration(days: 1)),
      lastDate: DateTime.now().add(const Duration(days: 400)),
      initialDateRange: DateTimeRange(start: _from, end: DateUtils.dateOnly(_to)),
    );
    if (r == null) return;
    setState(() {
      _from = r.start;
      _to = r.end.add(const Duration(hours: 23, minutes: 59));
    });
  }

  Future<void> _save() async {
    if (_title.text.trim().isEmpty || _msg.text.trim().isEmpty) {
      showSnack(context, context.t('greet_need_text'), error: true);
      return;
    }
    setState(() => _busy = true);
    try {
      await _repo.save(
        id: widget.edit?.id,
        by: widget.me,
        scope: widget.aptId == null ? 'platform' : 'apartment',
        apartmentId: widget.aptId,
        season: _season,
        title: _title.text.trim(),
        message: _msg.text.trim(),
        imageId: _imageId,
        audioId: _audioId,
        startsAt: _from,
        endsAt: _to,
        push: _push,
      );
      if (!mounted) return;
      Navigator.pop(context);
      showSnack(context, context.t('greet_saved'));
    } catch (_) {
      if (mounted) showSnack(context, context.t('err_generic'), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(context.t(widget.aptId == null ? 'greet_to_all' : 'greet_to_apt'), style: Theme.of(context).textTheme.bodySmall),
          const Gap(8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final s in greetingSeasons)
                ChoiceChip(
                  label: Text('${seasonEmoji(s)} ${context.t('greet_s_$s')}'),
                  selected: _season == s,
                  onSelected: (_) => setState(() {
                    _season = s;
                    _fill();
                  }),
                ),
            ],
          ),
          const Gap(12),
          TextField(controller: _title, decoration: InputDecoration(labelText: context.t('greet_f_title'))),
          const Gap(8),
          TextField(controller: _msg, minLines: 3, maxLines: 6, decoration: InputDecoration(labelText: context.t('greet_f_msg'))),
          const Gap(8),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.date_range_rounded),
            title: Text(context.t('greet_f_dates')),
            subtitle: Text('${Dates.day(_from)} ← ${Dates.day(_to)}'),
            onTap: _pickDates,
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.image_rounded),
            title: Text(context.t('greet_f_image')),
            subtitle: Text(_imageId == null ? context.t('greet_optional') : context.t('greet_added')),
            trailing: _imageId == null ? null : IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => setState(() => _imageId = null)),
            onTap: _busy ? null : _pickImage,
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.music_note_rounded),
            title: Text(context.t('greet_f_audio')),
            subtitle: Text(_audioId == null ? context.t('greet_audio_hint') : (_audioName ?? context.t('greet_added'))),
            trailing: _audioId == null ? null : IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => setState(() => _audioId = null)),
            onTap: _busy ? null : _pickAudio,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _push,
            title: Text(context.t('greet_f_push')),
            onChanged: (v) => setState(() => _push = v),
          ),
          const Gap(8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.visibility_rounded),
                  label: Text(context.t('greet_preview')),
                  onPressed: () => showGreeting(
                    context,
                    Greeting(
                      id: 'preview',
                      season: _season,
                      title: _title.text,
                      message: _msg.text,
                      imageId: _imageId,
                      audioId: _audioId,
                      createdByName: widget.me.displayName,
                    ),
                  ),
                ),
              ),
              const Gap(8),
              Expanded(
                child: FilledButton(
                  onPressed: _busy ? null : _save,
                  child: _busy
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : Text(context.t(widget.edit == null ? 'greet_publish' : 'save')),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
