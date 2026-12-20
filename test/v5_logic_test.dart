import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:madunia/core/models/apartment.dart';
import 'package:madunia/core/models/team_project.dart';
import 'package:madunia/core/reminders/reminder_settings.dart';
import 'package:madunia/core/sounds/audio_cutter.dart';
import 'package:madunia/core/sounds/tones.dart';

/// 16-bit mono WAV of [seconds] at 8 kHz.
Uint8List wav(double seconds) {
  const rate = 8000;
  final n = (rate * seconds).round();
  final b = ByteData(44 + n * 2);
  void s(int at, String v) {
    for (var i = 0; i < v.length; i++) {
      b.setUint8(at + i, v.codeUnitAt(i));
    }
  }
  s(0, 'RIFF');
  b.setUint32(4, 36 + n * 2, Endian.little);
  s(8, 'WAVE');
  s(12, 'fmt ');
  b.setUint32(16, 16, Endian.little);
  b.setUint16(20, 1, Endian.little);
  b.setUint16(22, 1, Endian.little);
  b.setUint32(24, rate, Endian.little);
  b.setUint32(28, rate * 2, Endian.little);
  b.setUint16(32, 2, Endian.little);
  b.setUint16(34, 16, Endian.little);
  s(36, 'data');
  b.setUint32(40, n * 2, Endian.little);
  return b.buffer.asUint8List();
}

/// [count] MPEG-1 Layer III frames, 128 kbps, 44.1 kHz (417 bytes each).
Uint8List mp3(int count) {
  final out = BytesBuilder();
  for (var i = 0; i < count; i++) {
    final f = Uint8List(417);
    f[0] = 0xFF;
    f[1] = 0xFB;
    f[2] = 0x90;
    f[3] = 0x64;
    out.add(f);
  }
  return out.takeBytes();
}

void main() {
  test('WAV: duration and exact cut', () {
    final w = wav(10);
    expect(AudioCutter.isWav(w), isTrue);
    expect(AudioCutter.duration(w)!.inMilliseconds, 10000);
    final c = AudioCutter.cut(w, const Duration(seconds: 2), const Duration(seconds: 5))!;
    expect(AudioCutter.duration(c)!.inMilliseconds, 3000);
  });

  test('MP3: frames are found and cut by time', () {
    final m = mp3(100); // 100 × 26.12 ms ≈ 2.61 s
    expect(AudioCutter.isMp3(m), isTrue);
    expect(AudioCutter.duration(m)!.inMilliseconds, closeTo(2612, 2));
    final c = AudioCutter.cut(m, const Duration(seconds: 1), const Duration(seconds: 2))!;
    expect(c.length % 417, 0);
    expect(c.length ~/ 417, inInclusiveRange(38, 40));
    expect(AudioCutter.cut(Uint8List.fromList([1, 2, 3]), Duration.zero, const Duration(seconds: 1)), isNull);
  });

  test('Vodafone Cash code is guessed from the wallet name', () {
    expect(PaymentInfo.guessUssd('فودافون كاش'), '*9*7*{n}*{a}#');
    expect(PaymentInfo.guessUssd('Orange Cash'), '');
  });

  test('USSD code is filled with number and amount', () {
    expect(PaymentInfo.fillUssd('*9*7*{n}*{a}#', number: '010 1234-5678', amount: 150), '*9*7*01012345678*150#');
    expect(PaymentInfo.fillUssd('*9*7*{n}*{a}#', number: '01012345678', amount: 12.5), '*9*7*01012345678*12.50#');
  });

  test('extra payment methods round-trip', () {
    const p = PaymentInfo(
      walletNumber: '0101',
      walletUssd: '*9*7*{n}*{a}#',
      instapayInside: true,
      extras: [PayMethod(id: 'a', label: 'Fawry', kind: 'link', value: 'https://fawry.com', inside: true)],
    );
    final back = PaymentInfo.fromMap(p.toMap());
    expect(back.walletUssd, p.walletUssd);
    expect(back.instapayInside, isTrue);
    expect(back.extras.single.label, 'Fawry');
    expect(back.extras.single.inside, isTrue);
    // old documents without the new fields still load
    expect(PaymentInfo.fromMap(const {'walletNumber': '1'}).extras, isEmpty);
  });

  test('project: single website image becomes the cover, cover written back', () {
    final p = TeamProject.fromMap(const {'title': 'X', 'image': 'abc'}, 'id');
    expect(p.images, ['abc']);
    expect(const TeamProject(id: '', title: 'Y', images: ['c1', 'c2']).toMap()['image'], 'c1');
  });

  test('tones: custom tone channel changes with the clip; defaults per purpose', () {
    const a = Tone(id: 'c1', label: 'x', kind: 'uri', value: 'content://a');
    const b = Tone(id: 'c1', label: 'x', kind: 'uri', value: 'content://b');
    expect(a.channelKey == b.channelKey, isFalse);
    expect(Tones.defaultFor(TonePurpose.salawat).id, 'salawat');
    expect(Tones.defaultFor('prayer_fajr').id, 'ela_salati');
  });

  test('salawat settings survive save / load', () {
    const s = ReminderSettings(salawatOn: true, salawatEvery: 20, salawatFrom: 9, salawatTo: 22);
    final back = ReminderSettings.fromJson(s.toJson());
    expect(back.salawatOn, isTrue);
    expect(back.salawatEvery, 20);
    expect(back.salawatFrom, 9);
    expect(back.salawatTo, 22);
    // on by default, every 30 minutes
    expect(ReminderSettings.fromJson(const {}).salawatOn, isTrue);
    expect(ReminderSettings.fromJson(const {}).salawatEvery, 30);
  });
}
