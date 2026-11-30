import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:gal/gal.dart';

/// Saving and opening files the same way on web, mobile and desktop.
class FileIO {
  FileIO._();

  static bool get _mobile =>
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  /// Web: downloads straight away. Mobile/desktop: "save as" dialog.
  /// Returns false if the person cancelled.
  static Future<bool> save(String fileName, Uint8List bytes) async {
    final out = await FilePicker.saveFile(fileName: fileName, bytes: bytes);
    return kIsWeb || out != null;
  }

  /// Images go to the phone's gallery (album "Madunia") with no dialog;
  /// on web / desktop they are saved as a file.
  /// Returns where it went: 'gallery' | 'file' | null (failed / cancelled).
  static Future<String?> saveImage(String fileName, Uint8List bytes) async {
    if (_mobile) {
      try {
        if (!await Gal.hasAccess(toAlbum: true)) {
          if (!await Gal.requestAccess(toAlbum: true)) return null;
        }
        await Gal.putImageBytes(bytes, album: 'Madunia', name: fileName.replaceAll('.png', ''));
        return 'gallery';
      } catch (_) {
        // fall back to a normal file
      }
    }
    return await save(fileName, bytes) ? 'file' : null;
  }

  /// Picks one data file (Excel / CSV / PDF / text) for import.
  static Future<(String name, Uint8List bytes)?> pickData() async {
    final f = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['xlsx', 'csv', 'pdf', 'txt', 'tsv'],
    );
    if (f == null) return null;
    return (f.name, await f.readAsBytes());
  }

  static String stamp([DateTime? d]) {
    final t = d ?? DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.year}${two(t.month)}${two(t.day)}_${two(t.hour)}${two(t.minute)}';
  }
}
