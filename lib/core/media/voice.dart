import 'dart:async';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:record/record.dart';

/// Records a voice note as 16 kHz mono WAV (same bytes on web and mobile,
/// ~32 KB per second, so a minute fits in one attachment).
class VoiceRecorder {
  static const sampleRate = 16000;
  static const maxDuration = Duration(seconds: 60);

  final _rec = AudioRecorder();
  final _buf = BytesBuilder(copy: false);
  StreamSubscription<Uint8List>? _sub;
  DateTime? _start;
  Timer? _limit;

  bool get recording => _start != null;
  Duration get elapsed => _start == null ? Duration.zero : DateTime.now().difference(_start!);

  Future<bool> start({VoidCallback? onLimit}) async {
    if (!await _rec.hasPermission()) return false;
    _buf.clear();
    final stream = await _rec.startStream(
      const RecordConfig(encoder: AudioEncoder.pcm16bits, sampleRate: sampleRate, numChannels: 1),
    );
    _sub = stream.listen(_buf.add);
    _start = DateTime.now();
    _limit = Timer(maxDuration, () => onLimit?.call());
    return true;
  }

  /// Returns (wav bytes, duration) or null if it was too short.
  Future<(Uint8List, int)?> stop() async {
    _limit?.cancel();
    final ms = elapsed.inMilliseconds;
    await _rec.stop();
    await _sub?.cancel();
    _sub = null;
    _start = null;
    final pcm = _buf.takeBytes();
    if (ms < 700 || pcm.isEmpty) return null;
    return (wav(pcm), ms);
  }

  Future<void> cancel() async {
    _limit?.cancel();
    await _rec.stop();
    await _sub?.cancel();
    _sub = null;
    _start = null;
    _buf.clear();
  }

  Future<void> dispose() async {
    await cancel();
    await _rec.dispose();
  }

  static Uint8List wav(Uint8List pcm, {int rate = sampleRate}) {
    final h = ByteData(44);
    void str(int o, String s) {
      for (var i = 0; i < s.length; i++) {
        h.setUint8(o + i, s.codeUnitAt(i));
      }
    }

    str(0, 'RIFF');
    h.setUint32(4, 36 + pcm.length, Endian.little);
    str(8, 'WAVE');
    str(12, 'fmt ');
    h.setUint32(16, 16, Endian.little);
    h.setUint16(20, 1, Endian.little); // PCM
    h.setUint16(22, 1, Endian.little); // mono
    h.setUint32(24, rate, Endian.little);
    h.setUint32(28, rate * 2, Endian.little);
    h.setUint16(32, 2, Endian.little);
    h.setUint16(34, 16, Endian.little);
    str(36, 'data');
    h.setUint32(40, pcm.length, Endian.little);
    return Uint8List.fromList([...h.buffer.asUint8List(), ...pcm]);
  }
}

/// Play / pause bar for a voice note.
class VoicePlayer extends StatefulWidget {
  final Future<Uint8List> Function() load;
  final int durationMs;
  final Color? color;
  const VoicePlayer({super.key, required this.load, required this.durationMs, this.color});

  @override
  State<VoicePlayer> createState() => _VoicePlayerState();
}

class _VoicePlayerState extends State<VoicePlayer> {
  final _player = AudioPlayer();
  Uint8List? _bytes;
  bool _loading = false;
  PlayerState _state = PlayerState.stopped;
  Duration _pos = Duration.zero;
  final List<StreamSubscription<Object?>> _subs = [];

  @override
  void initState() {
    super.initState();
    _subs.add(_player.onPlayerStateChanged.listen((s) => mounted ? setState(() => _state = s) : null));
    _subs.add(_player.onPositionChanged.listen((p) => mounted ? setState(() => _pos = p) : null));
    _subs.add(_player.onPlayerComplete.listen((_) => mounted ? setState(() => _pos = Duration.zero) : null));
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _player.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    if (_state == PlayerState.playing) {
      await _player.pause();
      return;
    }
    if (_bytes == null) {
      setState(() => _loading = true);
      try {
        _bytes = await widget.load();
      } finally {
        if (mounted) setState(() => _loading = false);
      }
    }
    if (_state == PlayerState.paused) {
      await _player.resume();
    } else {
      await _player.play(BytesSource(_bytes!, mimeType: 'audio/wav'));
    }
  }

  String _fmt(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final total = Duration(milliseconds: widget.durationMs);
    final p = total.inMilliseconds == 0 ? 0.0 : (_pos.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);
    return SizedBox(
      width: 220,
      child: Row(
        children: [
          IconButton(
            onPressed: _loading ? null : _toggle,
            icon: _loading
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : Icon(_state == PlayerState.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, color: widget.color),
          ),
          Expanded(child: LinearProgressIndicator(value: p, minHeight: 4, borderRadius: BorderRadius.circular(4))),
          const SizedBox(width: 8),
          Text(_fmt(_state == PlayerState.stopped ? total : _pos), style: const TextStyle(fontSize: 12)),
        ],
      ),
    );
  }
}
