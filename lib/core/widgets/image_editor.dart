import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../l10n/l10n.dart';

/// A small photo editor (same as the Sales app's) with no packages: crop (the frame), zoom (pinch, mouse wheel or the
/// slider), move (drag), rotate 90° and flip. Returns a square PNG of [outputSize] pixels, or null.
Future<Uint8List?> showImageEditor(BuildContext context, Uint8List bytes, {bool circle = true, int outputSize = 640}) async {
  ui.Image image;
  try {
    final codec = await ui.instantiateImageCodec(bytes);
    image = (await codec.getNextFrame()).image;
  } catch (_) {
    return null; // not an image the device can read
  }
  if (!context.mounted) return null;
  return showDialog<Uint8List>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _ImageEditorDialog(image: image, circle: circle, outputSize: outputSize),
  );
}

class _ImageEditorDialog extends StatefulWidget {
  final ui.Image image;
  final bool circle;
  final int outputSize;
  const _ImageEditorDialog({required this.image, required this.circle, required this.outputSize});

  @override
  State<_ImageEditorDialog> createState() => _ImageEditorDialogState();
}

class _EditState {
  double zoom = 1; // 1 = the photo just covers the frame
  Offset offset = Offset.zero; // in frame pixels
  int turns = 0; // quarter turns
  bool flip = false;
}

class _ImageEditorDialogState extends State<_ImageEditorDialog> {
  final _s = _EditState();
  double _startZoom = 1;
  Offset _startOffset = Offset.zero, _startFocal = Offset.zero;
  bool _saving = false;
  late bool _circle = widget.circle;

  static const double _frame = 300;

  void _setZoom(double z) => setState(() => _s.zoom = z.clamp(1.0, 6.0));

  Future<void> _save() async {
    setState(() => _saving = true);
    final out = widget.outputSize.toDouble();
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec, Rect.fromLTWH(0, 0, out, out));
    canvas.scale(out / _frame);
    _ImagePainter.paintImage(canvas, const Size(_frame, _frame), widget.image, _s);
    final img = await rec.endRecording().toImage(widget.outputSize, widget.outputSize);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    if (!mounted) return;
    Navigator.pop(context, data?.buffer.asUint8List());
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(context.t('img_edit_title'), style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(context.t('img_edit_hint'), style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 12),
            Center(
              child: Listener(
                // mouse wheel zoom
                onPointerSignal: (e) {
                  if (e is PointerScrollEvent) _setZoom(_s.zoom * (e.scrollDelta.dy > 0 ? 0.92 : 1.08));
                },
                child: GestureDetector(
                  onScaleStart: (d) {
                    _startZoom = _s.zoom;
                    _startOffset = _s.offset;
                    _startFocal = d.localFocalPoint;
                  },
                  onScaleUpdate: (d) => setState(() {
                    _s.zoom = (_startZoom * d.scale).clamp(1.0, 6.0);
                    _s.offset = _startOffset + (d.localFocalPoint - _startFocal);
                  }),
                  child: SizedBox.square(
                    dimension: _frame,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: CustomPaint(painter: _ImagePainter(widget.image, _s, circle: _circle, ring: scheme.primary)),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(children: [
              const Icon(Icons.zoom_out_rounded, size: 20),
              Expanded(child: Slider(value: _s.zoom, min: 1, max: 6, onChanged: _setZoom)),
              const Icon(Icons.zoom_in_rounded, size: 20),
            ]),
            Wrap(alignment: WrapAlignment.center, spacing: 4, children: [
              IconButton(tooltip: context.t('img_rotate_left'), icon: const Icon(Icons.rotate_left_rounded), onPressed: () => setState(() => _s.turns = (_s.turns + 3) % 4)),
              IconButton(tooltip: context.t('img_rotate_right'), icon: const Icon(Icons.rotate_right_rounded), onPressed: () => setState(() => _s.turns = (_s.turns + 1) % 4)),
              IconButton(tooltip: context.t('img_flip'), icon: const Icon(Icons.flip_rounded), onPressed: () => setState(() => _s.flip = !_s.flip)),
              IconButton(
                tooltip: _circle ? context.t('img_square') : context.t('img_circle'),
                icon: Icon(_circle ? Icons.crop_square_rounded : Icons.circle_outlined),
                onPressed: () => setState(() => _circle = !_circle),
              ),
              IconButton(
                tooltip: context.t('img_reset'),
                icon: const Icon(Icons.restart_alt_rounded),
                onPressed: () => setState(() {
                  _s.zoom = 1;
                  _s.offset = Offset.zero;
                  _s.turns = 0;
                  _s.flip = false;
                }),
              ),
            ]),
            const SizedBox(height: 8),
            Row(children: [
              TextButton(onPressed: _saving ? null : () => Navigator.pop(context), child: Text(context.t('cancel'))),
              const Spacer(),
              FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: _saving ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.check_rounded),
                label: Text(context.t('img_use')),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}

class _ImagePainter extends CustomPainter {
  final ui.Image image;
  final _EditState s;
  final bool circle;
  final Color? ring;
  _ImagePainter(this.image, this.s, {this.circle = true, this.ring});

  /// Draws the photo exactly as it will be saved (also used for the export).
  static void paintImage(Canvas canvas, Size size, ui.Image image, _EditState s) {
    final w = image.width.toDouble(), h = image.height.toDouble();
    final cover = math.max(size.width / (s.turns.isOdd ? h : w), size.height / (s.turns.isOdd ? w : h));
    final k = cover * s.zoom;
    canvas.save();
    canvas.translate(size.width / 2 + s.offset.dx, size.height / 2 + s.offset.dy);
    canvas.rotate(s.turns * math.pi / 2);
    canvas.scale(s.flip ? -k : k, k);
    canvas.drawImage(image, Offset(-w / 2, -h / 2), Paint()..filterQuality = FilterQuality.high);
    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF111111));
    paintImage(canvas, size, image, s);
    // dim what falls outside the crop
    final frame = Path()..addRect(Offset.zero & size);
    final hole = Path();
    final r = Rect.fromLTWH(10, 10, size.width - 20, size.height - 20);
    circle ? hole.addOval(r) : hole.addRRect(RRect.fromRectAndRadius(r, const Radius.circular(16)));
    if (circle) {
      canvas.drawPath(Path.combine(PathOperation.difference, frame, hole), Paint()..color = Colors.black.withValues(alpha: .55));
    }
    canvas.drawPath(hole, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = (ring ?? Colors.white).withValues(alpha: .9));
    // thirds grid, like a camera
    final g = Paint()..color = Colors.white.withValues(alpha: .18);
    for (var i = 1; i < 3; i++) {
      canvas.drawLine(Offset(r.left + r.width * i / 3, r.top), Offset(r.left + r.width * i / 3, r.bottom), g);
      canvas.drawLine(Offset(r.left, r.top + r.height * i / 3), Offset(r.right, r.top + r.height * i / 3), g);
    }
  }

  @override
  bool shouldRepaint(_ImagePainter o) => true;
}


/// Choose a photo (gallery or camera), then crop / zoom / rotate it.
/// Returns a square PNG of [outputSize] px (small enough to keep in Firestore).
Future<Uint8List?> pickAndEditPhoto(BuildContext context, {int outputSize = 320, bool circle = true}) async {
  ImageSource? src = ImageSource.gallery;
  if (!kIsWeb) {
    src = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.photo_library_rounded), title: Text(ctx.t('photo_gallery')), onTap: () => Navigator.pop(ctx, ImageSource.gallery)),
          ListTile(leading: const Icon(Icons.photo_camera_rounded), title: Text(ctx.t('photo_camera')), onTap: () => Navigator.pop(ctx, ImageSource.camera)),
        ]),
      ),
    );
  }
  if (src == null) return null;
  final x = await ImagePicker().pickImage(source: src, maxWidth: 1400, maxHeight: 1400, imageQuality: 90);
  if (x == null || !context.mounted) return null;
  final raw = await x.readAsBytes();
  if (!context.mounted) return null;
  return showImageEditor(context, raw, circle: circle, outputSize: outputSize);
}
