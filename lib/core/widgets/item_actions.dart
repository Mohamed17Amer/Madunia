import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../io/file_io.dart';
import '../l10n/l10n.dart';
import '../utils/launch.dart';
import 'ui.dart';

/// Wraps the whole app (see app.dart) so any screen can be captured.
final appShotKey = GlobalKey(debugLabel: 'app_shot');

/// PNG of the widget under [key] (null if it isn't on screen).
Future<Uint8List?> captureKey(GlobalKey key, {double ratio = 2}) async {
  final ro = key.currentContext?.findRenderObject();
  if (ro is! RenderRepaintBoundary) return null;
  final image = await ro.toImage(pixelRatio: ratio);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data?.buffer.asUint8List();
}

String _shotFile(String name) {
  final stamp = DateTime.now();
  return '${name}_${stamp.year}${stamp.month.toString().padLeft(2, '0')}'
      '${stamp.day.toString().padLeft(2, '0')}_${stamp.hour}${stamp.minute}${stamp.second}.png';
}

/// Saves a screenshot of [key] without asking (e.g. right after a payment).
/// Returns 'gallery' / 'file' / null.
Future<String?> autoShot(GlobalKey key, String name, {double ratio = 2}) async {
  try {
    final bytes = await captureKey(key, ratio: ratio);
    if (bytes == null) return null;
    return await FileIO.saveImage(_shotFile(name), bytes);
  } catch (_) {
    return null;
  }
}

/// Captures the widget under [key] as PNG and offers to save it.
Future<void> captureAndOffer(BuildContext context, GlobalKey key, String name) async {
  try {
    final ratio = MediaQuery.devicePixelRatioOf(context).clamp(1.0, 3.0);
    final bytes = await captureKey(key, ratio: ratio);
    if (bytes == null || !context.mounted) return;
    // Saved straight away (gallery on phones, download on web); the preview
    // is one tap away in the snack bar.
    final where = await FileIO.saveImage(_shotFile(name), bytes);
    if (!context.mounted) return;
    final m = ScaffoldMessenger.of(context);
    m.hideCurrentSnackBar();
    m.showSnackBar(
      SnackBar(
        content: Text(context.t(where == 'gallery' ? 'shot_saved_gallery' : (where == 'file' ? 'shot_saved_file' : 'err_generic'))),
        action: SnackBarAction(
          label: context.t('view'),
          onPressed: () {
            if (!context.mounted) return;
            showAppSheet<void>(
              context,
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.6),
                  child: ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.memory(bytes, fit: BoxFit.contain)),
                ),
              ),
            );
          },
        ),
      ),
    );
  } catch (_) {
    if (context.mounted) showSnack(context, context.t('err_generic'), error: true);
  }
}

/// AppBar action: screenshot of the current screen.
class ShotButton extends StatelessWidget {
  final String name;
  const ShotButton({super.key, this.name = 'madunia'});

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: context.t('screenshot'),
    icon: const Icon(Icons.photo_camera_outlined),
    onPressed: () => captureAndOffer(context, appShotKey, name),
  );
}

/// Long-press (or right-click) on any item: copy, edit, screenshot of the item.
class ItemActions extends StatefulWidget {
  final Widget child;
  final String Function() copyText;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final String shotName;

  const ItemActions({
    super.key,
    required this.child,
    required this.copyText,
    this.onEdit,
    this.onDelete,
    this.shotName = 'item',
  });

  @override
  State<ItemActions> createState() => _ItemActionsState();
}

class _ItemActionsState extends State<ItemActions> {
  final _key = GlobalKey();

  Future<void> _menu() async {
    final action = await showAppSheet<String>(
      context,
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.copy_rounded),
              title: Text(context.t('copy')),
              onTap: () => Navigator.pop(context, 'copy'),
            ),
            if (widget.onEdit != null)
              ListTile(
                leading: const Icon(Icons.edit_rounded),
                title: Text(context.t('edit')),
                onTap: () => Navigator.pop(context, 'edit'),
              ),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: Text(context.t('screenshot_item')),
              onTap: () => Navigator.pop(context, 'shot'),
            ),
            if (widget.onDelete != null)
              ListTile(
                leading: Icon(Icons.delete_outline_rounded, color: Theme.of(context).colorScheme.error),
                title: Text(
                  context.t('delete'),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
                onTap: () => Navigator.pop(context, 'delete'),
              ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'copy':
        await Launch.copy(widget.copyText());
        if (mounted) showSnack(context, context.t('copied'));
      case 'edit':
        widget.onEdit?.call();
      case 'delete':
        widget.onDelete?.call();
      case 'shot':
        // Wait for the sheet to close so it isn't in the picture.
        await Future<void>.delayed(const Duration(milliseconds: 350));
        if (mounted) await captureAndOffer(context, _key, widget.shotName);
    }
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    key: _key,
    child: GestureDetector(
      onLongPress: _menu,
      onSecondaryTap: _menu,
      child: widget.child,
    ),
  );
}
