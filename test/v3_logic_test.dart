import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:madunia/core/io/table_export.dart';
import 'package:madunia/core/io/table_import.dart';
import 'package:madunia/core/media/voice.dart';
import 'package:madunia/core/models/app_user.dart';
import 'package:madunia/core/utils/calc.dart';

void main() {
  group('calculator', () {
    test('order of operations and brackets', () {
      expect(Calc.eval('2+3*4'), 14);
      expect(Calc.eval('(2+3)*4'), 20);
      expect(Calc.eval('1000÷3'), closeTo(333.333, 0.001));
      expect(Calc.eval('٢٥٠×٣'), 750);
      expect(Calc.eval('200*15%'), 30);
      expect(Calc.eval('2+'), isNull);
    });
    test('show', () {
      expect(Calc.show(5), '5');
      expect(Calc.show(2.5), '2.5');
    });
  });

  group('import / export', () {
    const table = ExportTable(
      title: 'كشف',
      headers: ['الاسم', 'المبلغ'],
      rows: [
        ['أحمد', '100'],
        ['منى, علي', '50.5'],
      ],
    );

    test('csv round trip (quotes, BOM)', () async {
      final bytes = await TableExport.build(table, ExportFormat.csv);
      final rows = TableImport.read('x.csv', bytes);
      expect(rows.first, ['الاسم', 'المبلغ']);
      expect(rows[2], ['منى, علي', '50.5']);
    });

    test('xlsx round trip', () async {
      final bytes = await TableExport.build(table, ExportFormat.xlsx);
      final rows = TableImport.read('x.xlsx', bytes);
      expect(rows[1], ['الاسم', 'المبلغ']);
      expect(rows[2], ['أحمد', '100']);
    });

    test('docx is a zip', () async {
      final bytes = await TableExport.build(table, ExportFormat.docx);
      expect(bytes.sublist(0, 2), [0x50, 0x4B]);
    });

    test('tsv', () {
      final rows = TableImport.read('a.txt', Uint8List.fromList(utf8.encode('a\tb\n1\t2')));
      expect(rows, [
        ['a', 'b'],
        ['1', '2'],
      ]);
    });
  });

  test('wav header', () {
    final w = VoiceRecorder.wav(Uint8List(320));
    expect(ascii.decode(w.sublist(0, 4)), 'RIFF');
    expect(w.length, 44 + 320);
  });

  test('extra powers', () {
    const u = AppUser(id: '1', uniqueName: 'a', extraPerms: [AppPerm.ledger]);
    expect(u.has(AppPerm.ledger), isTrue);
    expect(u.has(AppPerm.bills), isFalse);
  });
}
