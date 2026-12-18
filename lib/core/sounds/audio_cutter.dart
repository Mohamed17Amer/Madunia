import 'dart:typed_data';

/// Cuts a piece out of an MP3 or WAV file in pure Dart (no ffmpeg), so a
/// person can pick the part of a song / adhan they want as a notification.
///
/// MP3: whole frames are kept (accuracy ≈ 26 ms). WAV: exact sample cut.
class AudioCutter {
  AudioCutter._();

  static bool isMp3(Uint8List b) => _mp3Start(b) != null;
  static bool isWav(Uint8List b) =>
      b.length > 44 && _ascii(b, 0, 4) == 'RIFF' && _ascii(b, 8, 4) == 'WAVE';
  static bool supported(Uint8List b) => isMp3(b) || isWav(b);

  /// Length of the audio, or null if the format isn't supported.
  static Duration? duration(Uint8List b) {
    if (isWav(b)) {
      final w = _wav(b);
      if (w == null) return null;
      return Duration(microseconds: (w.dataLen * 1000000 / w.byteRate).round());
    }
    final frames = _frames(b);
    if (frames.isEmpty) return null;
    final last = frames.last;
    return Duration(microseconds: ((last.start + last.dur) * 1000000).round());
  }

  /// The part between [from] and [to]; null if the format isn't supported.
  static Uint8List? cut(Uint8List b, Duration from, Duration to) {
    if (to <= from) return null;
    if (isWav(b)) return _cutWav(b, from, to);
    final frames = _frames(b);
    if (frames.isEmpty) return null;
    final f = from.inMicroseconds / 1e6, t = to.inMicroseconds / 1e6;
    final out = BytesBuilder(copy: false);
    for (final fr in frames) {
      if (fr.start + fr.dur <= f) continue;
      if (fr.start >= t) break;
      out.add(Uint8List.sublistView(b, fr.offset, fr.offset + fr.length));
    }
    final r = out.takeBytes();
    return r.isEmpty ? null : r;
  }

  // ---------------- MP3 ----------------

  static const _br1 = [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 0]; // MPEG1 L3
  static const _br2 = [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160, 0]; // MPEG2/2.5 L3
  static const _sr = {3: [44100, 48000, 32000], 2: [22050, 24000, 16000], 0: [11025, 12000, 8000]};

  /// Skips an ID3v2 tag at the start.
  static int _skipId3(Uint8List b) {
    if (b.length > 10 && _ascii(b, 0, 3) == 'ID3') {
      final size = (b[6] & 0x7f) << 21 | (b[7] & 0x7f) << 14 | (b[8] & 0x7f) << 7 | (b[9] & 0x7f);
      final footer = (b[5] & 0x10) != 0 ? 10 : 0;
      return 10 + size + footer;
    }
    return 0;
  }

  static _Frame? _frameAt(Uint8List b, int i) {
    if (i + 4 > b.length || b[i] != 0xFF || (b[i + 1] & 0xE0) != 0xE0) return null;
    final ver = (b[i + 1] >> 3) & 3; // 3 = MPEG1, 2 = MPEG2, 0 = MPEG2.5
    final layer = (b[i + 1] >> 1) & 3; // 1 = Layer III
    if (ver == 1 || layer != 1) return null;
    final bri = (b[i + 2] >> 4) & 0xF, sri = (b[i + 2] >> 2) & 3, pad = (b[i + 2] >> 1) & 1;
    if (bri == 0 || bri == 15 || sri == 3) return null;
    final kbps = (ver == 3 ? _br1 : _br2)[bri];
    final sr = _sr[ver]![sri];
    final samples = ver == 3 ? 1152 : 576;
    final len = (samples ~/ 8) * kbps * 1000 ~/ sr + pad;
    if (len < 24) return null;
    return _Frame(i, len, samples / sr);
  }

  static int? _mp3Start(Uint8List b) {
    var i = _skipId3(b);
    final limit = (i + 64 * 1024).clamp(0, b.length);
    for (; i < limit; i++) {
      final f = _frameAt(b, i);
      // two frames in a row = real MP3 data, not a stray 0xFF byte
      if (f != null && _frameAt(b, i + f.length) != null) return i;
    }
    return null;
  }

  static List<_Frame> _frames(Uint8List b) {
    final start = _mp3Start(b);
    if (start == null) return const [];
    final list = <_Frame>[];
    var i = start;
    var t = 0.0;
    var first = true;
    while (i < b.length) {
      final f = _frameAt(b, i);
      if (f == null) {
        i++; // resync after junk
        continue;
      }
      if (i + f.length > b.length) break;
      // The first frame may be a Xing/Info header with the OLD length: drop it.
      if (first && (_has(b, i, f.length, 'Xing') || _has(b, i, f.length, 'Info'))) {
        first = false;
        i += f.length;
        continue;
      }
      first = false;
      list.add(_Frame(i, f.length, f.dur, t));
      t += f.dur;
      i += f.length;
    }
    return list;
  }

  static bool _has(Uint8List b, int from, int len, String tag) {
    final end = (from + len.clamp(0, 64)).clamp(0, b.length) - tag.length;
    for (var i = from; i <= end; i++) {
      if (_ascii(b, i, tag.length) == tag) return true;
    }
    return false;
  }

  // ---------------- WAV ----------------

  static _Wav? _wav(Uint8List b) {
    final d = ByteData.sublistView(b);
    var i = 12;
    int? fmtAt, dataAt, dataLen;
    while (i + 8 <= b.length) {
      final id = _ascii(b, i, 4);
      final size = d.getUint32(i + 4, Endian.little);
      if (id == 'fmt ') fmtAt = i + 8;
      if (id == 'data') {
        dataAt = i + 8;
        dataLen = size.clamp(0, b.length - dataAt);
        break;
      }
      i += 8 + size + (size & 1);
    }
    if (fmtAt == null || dataAt == null || dataLen == null) return null;
    final byteRate = d.getUint32(fmtAt + 8, Endian.little);
    final align = d.getUint16(fmtAt + 12, Endian.little);
    if (byteRate == 0 || align == 0) return null;
    return _Wav(fmtAt, dataAt, dataLen, byteRate, align);
  }

  static Uint8List? _cutWav(Uint8List b, Duration from, Duration to) {
    final w = _wav(b);
    if (w == null) return null;
    int pos(Duration x) {
      final raw = (x.inMicroseconds * w.byteRate / 1e6).floor();
      return (raw - raw % w.align).clamp(0, w.dataLen);
    }
    final s = pos(from), e = pos(to);
    if (e <= s) return null;
    final fmtLen = ByteData.sublistView(b).getUint32(w.fmtAt - 4, Endian.little);
    final fmt = Uint8List.sublistView(b, w.fmtAt, w.fmtAt + fmtLen);
    final dataLen = e - s;
    final out = BytesBuilder(copy: false);
    final head = ByteData(12 + 8 + fmtLen + 8);
    void str(int at, String v) {
      for (var k = 0; k < v.length; k++) {
        head.setUint8(at + k, v.codeUnitAt(k));
      }
    }
    str(0, 'RIFF');
    head.setUint32(4, 4 + 8 + fmtLen + 8 + dataLen, Endian.little);
    str(8, 'WAVE');
    str(12, 'fmt ');
    head.setUint32(16, fmtLen, Endian.little);
    final h = head.buffer.asUint8List();
    h.setRange(20, 20 + fmtLen, fmt);
    str(20 + fmtLen, 'data');
    head.setUint32(24 + fmtLen, dataLen, Endian.little);
    out
      ..add(h)
      ..add(Uint8List.sublistView(b, w.dataAt + s, w.dataAt + e));
    return out.takeBytes();
  }

  static String _ascii(Uint8List b, int at, int n) =>
      at + n > b.length ? '' : String.fromCharCodes(b.sublist(at, at + n));
}

class _Frame {
  final int offset;
  final int length;
  final double dur;
  final double start;
  const _Frame(this.offset, this.length, this.dur, [this.start = 0]);
}

class _Wav {
  final int fmtAt;
  final int dataAt;
  final int dataLen;
  final int byteRate;
  final int align;
  const _Wav(this.fmtAt, this.dataAt, this.dataLen, this.byteRate, this.align);
}
