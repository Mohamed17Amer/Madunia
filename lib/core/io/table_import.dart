import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

/// Reads a table (rows of cells) out of an Excel, CSV, text or PDF file.
class TableImport {
  TableImport._();

  static List<List<String>> read(String fileName, Uint8List bytes) {
    final ext = fileName.contains('.') ? fileName.split('.').last.toLowerCase() : '';
    final rows = switch (ext) {
      'xlsx' => xlsx(bytes),
      'pdf' => pdfRows(bytes),
      _ => delimited(_decode(bytes)),
    };
    return rows.where((r) => r.any((c) => c.trim().isNotEmpty)).map((r) => r.map((c) => c.trim()).toList()).toList();
  }

  static String _decode(Uint8List b) {
    var bytes = b;
    if (bytes.length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF) bytes = bytes.sublist(3);
    return utf8.decode(bytes, allowMalformed: true);
  }

  /// CSV / TSV / semicolon, with quotes.
  static List<List<String>> delimited(String text) {
    final first = text.split('\n').first;
    final sep = first.contains('\t')
        ? '\t'
        : (';'.allMatches(first).length > ','.allMatches(first).length ? ';' : ',');
    final rows = <List<String>>[];
    var row = <String>[];
    final cell = StringBuffer();
    var quoted = false;
    for (var i = 0; i < text.length; i++) {
      final ch = text[i];
      if (quoted) {
        if (ch == '"') {
          if (i + 1 < text.length && text[i + 1] == '"') {
            cell.write('"');
            i++;
          } else {
            quoted = false;
          }
        } else {
          cell.write(ch);
        }
      } else if (ch == '"') {
        quoted = true;
      } else if (ch == sep) {
        row.add(cell.toString());
        cell.clear();
      } else if (ch == '\n' || ch == '\r') {
        if (ch == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
        row.add(cell.toString());
        cell.clear();
        rows.add(row);
        row = <String>[];
      } else {
        cell.write(ch);
      }
    }
    if (cell.isNotEmpty || row.isNotEmpty) {
      row.add(cell.toString());
      rows.add(row);
    }
    return rows;
  }

  static int _colIndex(String ref) {
    var n = 0;
    for (final c in ref.codeUnits) {
      if (c < 65 || c > 90) break;
      n = n * 26 + (c - 64);
    }
    return n - 1;
  }

  static String _unx(String s) => s
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&amp;', '&');

  /// First sheet of an .xlsx (shared strings, inline strings, numbers).
  static List<List<String>> xlsx(Uint8List bytes) {
    final zip = ZipDecoder().decodeBytes(bytes);
    String? file(String name) {
      final f = zip.findFile(name);
      return f == null ? null : utf8.decode(f.content, allowMalformed: true);
    }

    final shared = <String>[];
    final ss = file('xl/sharedStrings.xml');
    if (ss != null) {
      for (final si in RegExp(r'<si>(.*?)</si>', dotAll: true).allMatches(ss)) {
        final parts = RegExp(r'<t[^>]*>(.*?)</t>', dotAll: true).allMatches(si.group(1)!).map((m) => _unx(m.group(1)!));
        shared.add(parts.join());
      }
    }
    final sheet = file('xl/worksheets/sheet1.xml') ??
        zip.files.where((f) => f.name.startsWith('xl/worksheets/sheet')).map((f) => utf8.decode(f.content)).firstOrNull;
    if (sheet == null) return const [];
    final rows = <List<String>>[];
    for (final rm in RegExp(r'<row[^>]*>(.*?)</row>', dotAll: true).allMatches(sheet)) {
      final row = <String>[];
      for (final cm in RegExp(r'<c\s([^>]*?)(?:/>|>(.*?)</c>)', dotAll: true).allMatches(rm.group(1)!)) {
        final attrs = cm.group(1)!;
        final inner = cm.group(2) ?? '';
        final ref = RegExp(r'r="([A-Z]+)\d+"').firstMatch(attrs)?.group(1);
        final idx = ref == null ? row.length : _colIndex(ref);
        while (row.length < idx) {
          row.add('');
        }
        final type = RegExp(r't="(\w+)"').firstMatch(attrs)?.group(1);
        final v = RegExp(r'<v>(.*?)</v>', dotAll: true).firstMatch(inner)?.group(1);
        String text;
        if (type == 's' && v != null) {
          final i = int.tryParse(v) ?? -1;
          text = i >= 0 && i < shared.length ? shared[i] : '';
        } else if (type == 'inlineStr') {
          text = RegExp(r'<t[^>]*>(.*?)</t>', dotAll: true).allMatches(inner).map((m) => _unx(m.group(1)!)).join();
        } else {
          text = _unx(v ?? '');
          final n = double.tryParse(text);
          if (n != null && n == n.roundToDouble()) text = n.toStringAsFixed(0);
        }
        row.add(text);
      }
      rows.add(row);
    }
    return rows;
  }

  /// Text out of a PDF, one row per line; cells split on tabs, "|" or 2+ spaces.
  static List<List<String>> pdfRows(Uint8List bytes) {
    final doc = PdfDocument(inputBytes: bytes);
    try {
      final text = PdfTextExtractor(doc).extractText();
      return text
          .split(RegExp(r'\r?\n'))
          .map((l) => l.split(RegExp(r'\t|\s*\|\s*|\s{2,}')).where((c) => c.trim().isNotEmpty).toList())
          .toList();
    } finally {
      doc.dispose();
    }
  }
}
