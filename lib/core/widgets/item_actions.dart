import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../l10n/l10n.dart';
import '../utils/launch.dart';
import 'ui.dart';

/// Wraps the whole app (see app.dart) so any screen can be captured.
final appShotKey = GlobalKey(debugLabel: 'app_shot');

/// Captures the widget under [key] as PNG and offers to save it.
Future<void> captureAndOffer(BuildContext context, GlobalKey key, String name) async {
  final ro = key.currentContext?.findRenderObject();
  if (ro is! RenderRepaintBoundary) return;
  try {
    final ratio = MediaQuery.devicePixelRatioOf(context).clamp(1.0, 3.0);
    final image = await ro.toImage(pixelRatio: ratio);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (data == null || !context.mounted) return;
    final bytes = data.buffer.asUint8List();
    final stamp = DateTime.now();
    final file = '${name}_${stamp.year}${stamp.month.toString().padLeft(2, '0')}'
        '${stamp.day.toString().padLeft(2, '0')}_${stamp.hour}${stamp.minute}.png';
    await showAppSheet<void>(
      context,
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              context.t('screenshot'),
              style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const Gap(12),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.5),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.memory(bytes, fit: BoxFit.contain),
              ),
            ),
            const Gap(14),
            FilledButton.icon(
              icon: const Icon(Icons.download_rounded),
              label: Text(context.t('save_image')),
              onPressed: () async {
                try {
                  final out = await FilePicker.saveFile(fileName: file, bytes: bytes);
                  if (out != null && context.mounted) {
                    Navigator.pop(context);
                    showSnack(context, context.t('file_saved'));
                  }
                } catch (_) {
                  if (context.mounted) showSnack(context, context.t('err_generic'), error: true);
                }
              },
            ),
          ],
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
