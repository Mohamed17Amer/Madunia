import 'dart:async';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/l10n/l10n.dart';
import '../../core/notify/local_notifier.dart';
import '../../core/sounds/audio_cutter.dart';
import '../../core/sounds/tones.dart';
import '../../core/widgets/ui.dart';

String toneLabel(BuildContext context, Tone t) => t.custom ? t.label : context.t(t.label);

/// Plays [t] the way the phone will: as a real notification.
Future<void> testTone(BuildContext context, Tone t, {NotifyChannel channel = NotifyChannel.prayer}) async {
  if (!LocalNotifier.supported) {
    showSnack(context, context.t('reminders_phone_only'));
    return;
  }
  await LocalNotifier.instance.requestPermission();
  if (!context.mounted) return;
  await LocalNotifier.instance.show(NotifyIds.live - 2, context.t('tone_test_title'), toneLabel(context, t), channel: channel, tone: t);
}

/// Pick the tone for one purpose (a prayer, the salawat reminder ...).
Future<Tone?> pickTone(BuildContext context, {required String title, required Tone current, NotifyChannel channel = NotifyChannel.prayer}) async {
  var list = await Tones.all();
  if (!context.mounted) return null;
  return showAppSheet<Tone>(
    context,
    StatefulBuilder(
      builder: (context, set) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(title, style: Theme.of(context).textTheme.titleLarge),
            ),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.55),
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final t in list)
                    ListTile(
                      leading: Icon(t.id == current.id ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded),
                      title: Text(toneLabel(context, t)),
                      subtitle: t.custom ? Text(context.t('tone_custom')) : null,
                      trailing: IconButton(
                        tooltip: context.t('tone_try'),
                        icon: const Icon(Icons.play_circle_outline_rounded),
                        onPressed: () => testTone(context, t, channel: channel),
                      ),
                      onTap: () => Navigator.pop(context, t),
                    ),
                ],
              ),
            ),
            if (Tones.canMakeCustom)
              TextButton.icon(
                icon: const Icon(Icons.content_cut_rounded),
                label: Text(context.t('tone_new_clip')),
                onPressed: () async {
                  final made = await Navigator.of(context).push<List<Tone>>(MaterialPageRoute(builder: (_) => const ClipEditorPage()));
                  if (made == null || made.isEmpty) return;
                  list = await Tones.all();
                  set(() {});
                },
              ),
          ],
        ),
      ),
    ),
  );
}

/// The sound library: shipped tones and the person's own clips.
class TonesPage extends StatefulWidget {
  const TonesPage({super.key});

  @override
  State<TonesPage> createState() => _TonesPageState();
}

class _TonesPageState extends State<TonesPage> {
  List<Tone>? _custom;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final c = await Tones.custom();
    if (mounted) setState(() => _custom = c);
  }

  @override
  Widget build(BuildContext context) {
    final c = _custom;
    return Scaffold(
      appBar: AppBar(title: Text(context.t('tones_title'))),
      floatingActionButton: Tones.canMakeCustom
          ? FloatingActionButton.extended(
              icon: const Icon(Icons.content_cut_rounded),
              label: Text(context.t('tone_new_clip')),
              onPressed: () async {
                await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ClipEditorPage()));
                await _load();
              },
            )
          : null,
      body: c == null
          ? const LoadingView()
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
              children: [
                Constrained(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(context.t('tones_hint'), style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                      SectionTitle(context.t('tones_builtin')),
                      Card(
                        child: Column(
                          children: [
                            for (final t in Tones.builtIns)
                              ListTile(
                                leading: const Icon(Icons.music_note_rounded),
                                title: Text(toneLabel(context, t)),
                                trailing: IconButton(icon: const Icon(Icons.play_circle_outline_rounded), onPressed: () => testTone(context, t)),
                              ),
                          ],
                        ),
                      ),
                      SectionTitle(context.t('tones_mine')),
                      if (c.isEmpty) Text(context.t('tones_mine_empty')),
                      Card(
                        child: Column(
                          children: [
                            for (final t in c)
                              ListTile(
                                leading: const Icon(Icons.graphic_eq_rounded),
                                title: Text(t.label),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(icon: const Icon(Icons.play_circle_outline_rounded), onPressed: () => testTone(context, t)),
                                    IconButton(
                                      icon: const Icon(Icons.delete_outline_rounded),
                                      onPressed: () async {
                                        final ok = await confirm(context, title: context.t('delete'), danger: true, okText: context.t('delete'));
                                        if (!ok) return;
                                        await Tones.remove(t);
                                        await _load();
                                      },
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

/// Choose a sound (a file on the phone or one shipped with the app), pick
/// the part you want with the slider, listen, and save it as a tone —
/// or split the whole sound into several tones at once.
class ClipEditorPage extends StatefulWidget {
  const ClipEditorPage({super.key});

  @override
  State<ClipEditorPage> createState() => _ClipEditorPageState();
}

class _ClipEditorPageState extends State<ClipEditorPage> {
  static const _maxClip = 30.0; // seconds — longer sounds are cut by the phone anyway
  final _player = AudioPlayer();
  final _name = TextEditingController();
  Uint8List? _bytes;
  String _source = '';
  double _len = 0;
  RangeValues _range = const RangeValues(0, 15);
  bool _playing = false;
  bool _busy = false;
  int _splitEvery = 20;
  Timer? _stopTimer;
  final _made = <Tone>[];

  @override
  void dispose() {
    _stopTimer?.cancel();
    _player.dispose();
    _name.dispose();
    super.dispose();
  }

  void _use(Uint8List b, String name) {
    final d = AudioCutter.duration(b);
    if (d == null) {
      showSnack(context, context.t('tone_bad_format'), error: true);
      return;
    }
    final len = d.inMilliseconds / 1000;
    setState(() {
      _bytes = b;
      _source = name;
      _len = len;
      _range = RangeValues(0, len < 15 ? len : 15);
      if (_name.text.isEmpty) _name.text = name.replaceAll(RegExp(r'\.(mp3|wav)$', caseSensitive: false), '');
    });
  }

  Future<void> _pickFile() async {
    final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: const ['mp3', 'wav']);
    if (f == null) return;
    final b = await f.readAsBytes();
    if (mounted) _use(b, f.name);
  }

  Future<void> _pickBuiltIn(String asset, String labelKey) async {
    final data = await rootBundle.load(asset);
    if (mounted) _use(data.buffer.asUint8List(), context.t(labelKey));
  }

  Future<void> _play() async {
    final b = _bytes;
    if (b == null) return;
    if (_playing) {
      await _player.stop();
      _stopTimer?.cancel();
      setState(() => _playing = false);
      return;
    }
    final clip = AudioCutter.cut(b, _ms(_range.start), _ms(_range.end));
    if (clip == null) return;
    setState(() => _playing = true);
    await _player.play(BytesSource(clip, mimeType: AudioCutter.isWav(b) ? 'audio/wav' : 'audio/mpeg'));
    _stopTimer = Timer(_ms(_range.end - _range.start + 0.3), () {
      _player.stop();
      if (mounted) setState(() => _playing = false);
    });
  }

  Duration _ms(double s) => Duration(milliseconds: (s * 1000).round());

  Future<Tone?> _saveRange(double from, double to, String label) async {
    final b = _bytes!;
    final clip = AudioCutter.cut(b, _ms(from), _ms(to));
    if (clip == null) return null;
    final t = await Tones.addCustom(label, clip, wav: AudioCutter.isWav(b));
    _made.add(t);
    return t;
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      final t = await _saveRange(_range.start, _range.end, _name.text);
      if (!mounted) return;
      showSnack(context, t == null ? context.t('err_generic') : context.tf('tone_saved', {'name': t.label}), error: t == null);
    } catch (_) {
      if (mounted) showSnack(context, context.t('err_generic'), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _split() async {
    setState(() => _busy = true);
    var i = 0;
    try {
      for (double s = 0; s < _len - 1; s += _splitEvery) {
        i++;
        final e = (s + _splitEvery).clamp(0, _len).toDouble();
        await _saveRange(s, e, '${_name.text.trim().isEmpty ? context.t('tone_custom') : _name.text.trim()} $i');
      }
      if (mounted) showSnack(context, context.tf('tone_split_done', {'n': i}));
    } catch (_) {
      if (mounted) showSnack(context, context.t('err_generic'), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _fmt(double s) => '${(s ~/ 60)}:${(s % 60).floor().toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final b = _bytes;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_made);
      },
      child: Scaffold(
        appBar: AppBar(title: Text(context.t('tone_new_clip'))),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Constrained(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(context.t('tone_editor_hint'), style: TextStyle(color: cs.onSurfaceVariant)),
                  const Gap(12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.tonalIcon(icon: const Icon(Icons.folder_open_rounded), label: Text(context.t('tone_from_file')), onPressed: _pickFile),
                      for (final e in Tones.sources.entries)
                        OutlinedButton.icon(icon: const Icon(Icons.library_music_rounded), label: Text(context.t(e.value)), onPressed: () => _pickBuiltIn(e.key, e.value)),
                    ],
                  ),
                  if (b != null) ...[
                    const Gap(16),
                    Text('$_source · ${_fmt(_len)}', style: const TextStyle(fontWeight: FontWeight.w700)),
                    RangeSlider(
                      values: _range,
                      min: 0,
                      max: _len,
                      divisions: (_len * 4).round().clamp(1, 4000),
                      labels: RangeLabels(_fmt(_range.start), _fmt(_range.end)),
                      onChanged: (v) {
                        var r = v;
                        // a notification tone: at most 30 seconds
                        if (r.end - r.start > _maxClip) {
                          r = v.start != _range.start ? RangeValues(r.start, r.start + _maxClip) : RangeValues(r.end - _maxClip, r.end);
                        }
                        setState(() => _range = r);
                      },
                    ),
                    Text(
                      context.tf('tone_range', {'from': _fmt(_range.start), 'to': _fmt(_range.end), 'n': (_range.end - _range.start).toStringAsFixed(1)}),
                      textAlign: TextAlign.center,
                    ),
                    const Gap(8),
                    FilledButton.tonalIcon(
                      icon: Icon(_playing ? Icons.stop_rounded : Icons.play_arrow_rounded),
                      label: Text(context.t(_playing ? 'stop' : 'tone_listen')),
                      onPressed: _play,
                    ),
                    const Gap(12),
                    TextField(controller: _name, decoration: InputDecoration(labelText: context.t('tone_name'))),
                    const Gap(10),
                    FilledButton.icon(
                      icon: const Icon(Icons.save_rounded),
                      label: Text(context.t('tone_save_clip')),
                      onPressed: _busy ? null : _save,
                    ),
                    SectionTitle(context.t('tone_split')),
                    Row(
                      children: [
                        Expanded(
                          child: Wrap(
                            spacing: 6,
                            children: [
                              for (final n in const [10, 15, 20, 30])
                                ChoiceChip(label: Text(context.tf('n_seconds', {'n': n})), selected: _splitEvery == n, onSelected: (_) => setState(() => _splitEvery = n)),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const Gap(6),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.call_split_rounded),
                      label: Text(context.tf('tone_split_btn', {'n': (_len / _splitEvery).ceil()})),
                      onPressed: _busy ? null : _split,
                    ),
                    if (_made.isNotEmpty) ...[
                      const Gap(12),
                      Text(context.tf('tone_made_n', {'n': _made.length}), style: TextStyle(color: cs.primary)),
                    ],
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
