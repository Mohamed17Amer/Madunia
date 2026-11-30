import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../l10n/l10n.dart';
import '../widgets/ui.dart';
import 'file_io.dart';

enum ExportFormat { pdf, xlsx, csv, docx, txt }

/// A titled table that can be written as PDF, Excel, CSV, Word or text.
class ExportTable {
  final String title;
  final List<String> headers;
  final List<List<String>> rows;
  /// Lines under the table (totals, notes).
  final List<String> footer;
  const ExportTable({required this.title, required this.headers, required this.rows, this.footer = const []});
}

/// Bottom sheet: pick a format, the file is built and saved / downloaded.
Future<void> showExportSheet(BuildContext context, ExportTable table, {String fileBase = 'madunia'}) async {
  final f = await showAppSheet<ExportFormat>(
    context,
    Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(context.t('export_as'), style: Theme.of(context).textTheme.titleMedium),
          for (final (fmt, icon, label) in [
            (ExportFormat.pdf, Icons.picture_as_pdf_rounded, 'PDF'),
            (ExportFormat.xlsx, Icons.grid_on_rounded, 'Excel (.xlsx)'),
            (ExportFormat.csv, Icons.table_rows_rounded, 'CSV'),
            (ExportFormat.docx, Icons.description_rounded, 'Word (.docx)'),
            (ExportFormat.txt, Icons.notes_rounded, context.t('export_txt')),
          ])
            ListTile(leading: Icon(icon), title: Text(label), onTap: () => Navigator.pop(context, fmt)),
        ],
      ),
    ),
  );
  if (f == null || !context.mounted) return;
  try {
    final bytes = await TableExport.build(table, f);
    final name = '${fileBase}_${FileIO.stamp()}.${f.name}';
    final ok = await FileIO.save(name, bytes);
    if (ok && context.mounted) showSnack(context, context.t('file_saved'));
  } catch (_) {
    if (context.mounted) showSnack(context, context.t('err_generic'), error: true);
  }
}

class TableExport {
  TableExport._();

  static Future<Uint8List> build(ExportTable t, ExportFormat f) async => switch (f) {
    ExportFormat.txt => Uint8List.fromList(utf8.encode(text(t))),
    // BOM so Excel shows Arabic correctly.
    ExportFormat.csv => Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode(csv(t))]),
    ExportFormat.xlsx => xlsx(t),
    ExportFormat.docx => docx(t),
    ExportFormat.pdf => await pdf(t),
  };

  static String text(ExportTable t) {
    final b = StringBuffer()..writeln(t.title)..writeln('=' * 30);
    for (final r in t.rows) {
      for (var i = 0; i < r.length; i++) {
        final h = i < t.headers.length ? t.headers[i] : '';
        if (r[i].trim().isEmpty) continue;
        b.writeln('$h: ${r[i]}');
      }
      b.writeln('-' * 30);
    }
    for (final l in t.footer) {
      b.writeln(l);
    }
    return b.toString();
  }

  static String _csvCell(String v) =>
      v.contains(RegExp(r'[",\n\r]')) ? '"${v.replaceAll('"', '""')}"' : v;

  static String csv(ExportTable t) {
    final b = StringBuffer()..writeln(t.headers.map(_csvCell).join(','));
    for (final r in t.rows) {
      b.writeln(r.map(_csvCell).join(','));
    }
    return b.toString();
  }

  static String _x(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');

  static String _col(int i) {
    var n = i + 1;
    var s = '';
    while (n > 0) {
      final m = (n - 1) % 26;
      s = String.fromCharCode(65 + m) + s;
      n = (n - m - 1) ~/ 26;
    }
    return s;
  }

  static Uint8List _zip(Map<String, String> files) {
    final a = Archive();
    files.forEach((name, content) {
      final data = utf8.encode(content);
      a.addFile(ArchiveFile(name, data.length, data));
    });
    // archive 3 returns List<int>?, archive 4 List<int>: works with both.
    final Object? out = ZipEncoder().encode(a);
    return Uint8List.fromList(out is List<int> ? out : const <int>[]);
  }

  /// Minimal Office Open XML workbook (one right-to-left sheet).
  static Uint8List xlsx(ExportTable t) {
    final rows = StringBuffer();
    void row(int r, List<String> cells, {bool bold = false}) {
      rows.write('<row r="${r + 1}">');
      for (var c = 0; c < cells.length; c++) {
        final ref = '${_col(c)}${r + 1}';
        final v = cells[c];
        final n = double.tryParse(v.replaceAll(',', ''));
        final s = bold ? ' s="1"' : '';
        if (n != null && !bold && !v.startsWith('0')) {
          rows.write('<c r="$ref"$s><v>$n</v></c>');
        } else {
          rows.write('<c r="$ref" t="inlineStr"$s><is><t xml:space="preserve">${_x(v)}</t></is></c>');
        }
      }
      rows.write('</row>');
    }

    var r = 0;
    row(r++, [t.title], bold: true);
    row(r++, t.headers, bold: true);
    for (final x in t.rows) {
      row(r++, x);
    }
    for (final f in t.footer) {
      row(r++, [f], bold: true);
    }
    return _zip({
      '[Content_Types].xml': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
          '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
          '<Default Extension="xml" ContentType="application/xml"/>'
          '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
          '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
          '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
          '</Types>',
      '_rels/.rels': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
          '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
          '</Relationships>',
      'xl/workbook.xml': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
          'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
          '<sheets><sheet name="Madunia" sheetId="1" r:id="rId1"/></sheets></workbook>',
      'xl/_rels/workbook.xml.rels': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
          '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
          '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
          '</Relationships>',
      'xl/styles.xml': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
          '<fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font></fonts>'
          '<fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills>'
          '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>'
          '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
          '<cellXfs count="2"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
          '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/></cellXfs>'
          '</styleSheet>',
      'xl/worksheets/sheet1.xml': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
          '<sheetViews><sheetView rightToLeft="1" workbookViewId="0"/></sheetViews>'
          '<sheetData>$rows</sheetData></worksheet>',
    });
  }

  /// Minimal Word document: title + right-to-left table.
  static Uint8List docx(ExportTable t) {
    String p(String text, {bool bold = false, int size = 22}) =>
        '<w:p><w:pPr><w:bidi/><w:jc w:val="right"/></w:pPr><w:r><w:rPr>${bold ? '<w:b/>' : ''}<w:rtl/>'
        '<w:sz w:val="$size"/><w:szCs w:val="$size"/></w:rPr><w:t xml:space="preserve">${_x(text)}</w:t></w:r></w:p>';
    String cell(String text, {bool bold = false}) =>
        '<w:tc><w:tcPr><w:tcW w:w="0" w:type="auto"/></w:tcPr>${p(text, bold: bold, size: 20)}</w:tc>';
    final table = StringBuffer(
      '<w:tbl><w:tblPr><w:bidiVisual/><w:tblStyle w:val="TableGrid"/><w:tblW w:w="5000" w:type="pct"/>'
      '<w:tblBorders><w:top w:val="single" w:sz="4"/><w:left w:val="single" w:sz="4"/><w:bottom w:val="single" w:sz="4"/>'
      '<w:right w:val="single" w:sz="4"/><w:insideH w:val="single" w:sz="4"/><w:insideV w:val="single" w:sz="4"/></w:tblBorders></w:tblPr>',
    );
    table.write('<w:tr>${t.headers.map((h) => cell(h, bold: true)).join()}</w:tr>');
    for (final r in t.rows) {
      table.write('<w:tr>${r.map(cell).join()}</w:tr>');
    }
    table.write('</w:tbl>');
    final body = '${p(t.title, bold: true, size: 32)}$table${t.footer.map((f) => p(f, bold: true)).join()}';
    return _zip({
      '[Content_Types].xml': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
          '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
          '<Default Extension="xml" ContentType="application/xml"/>'
          '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
          '</Types>',
      '_rels/.rels': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
          '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>'
          '</Relationships>',
      'word/document.xml': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
          '<w:body>$body<w:sectPr><w:bidi/></w:sectPr></w:body></w:document>',
    });
  }

  static Future<Uint8List> pdf(ExportTable t) async {
    final regular = pw.Font.ttf(await rootBundle.load('assets/fonts/Cairo-Regular.ttf'));
    final bold = pw.Font.ttf(await rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    final doc = pw.Document(theme: pw.ThemeData.withFont(base: regular, bold: bold));
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        textDirection: pw.TextDirection.rtl,
        margin: const pw.EdgeInsets.all(28),
        build: (_) => [
          pw.Text(t.title, style: pw.TextStyle(font: bold, fontSize: 18)),
          pw.SizedBox(height: 10),
          pw.TableHelper.fromTextArray(
            headers: t.headers,
            data: t.rows,
            cellAlignment: pw.Alignment.centerRight,
            headerAlignment: pw.Alignment.centerRight,
            headerStyle: pw.TextStyle(font: bold, fontSize: 10),
            cellStyle: const pw.TextStyle(fontSize: 9.5),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
          ),
          pw.SizedBox(height: 10),
          for (final f in t.footer) pw.Text(f, style: pw.TextStyle(font: bold)),
          pw.SizedBox(height: 16),
          pw.Text('Powered by Amer And Mannona Apps', style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
        ],
      ),
    );
    return doc.save();
  }
}
