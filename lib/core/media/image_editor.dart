
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

import '../l10n/l10n.dart';
import '../widgets/ui.dart';

/// Photo editor (like the ERP sales / Gawda one): crop, rotate, flip,
/// brightness / contrast. Returns the edited JPEG, or null if cancelled.
Future<Uint8List?> editImage(BuildContext context, Uint8List bytes) =>
    Navigator.of(context).push<Uint8List>(
      MaterialPageRoute(fullscreenDialog: true, builder: (_) => _ImageEditor(bytes: bytes)),
    );

class _Edit {
  final int turns; // quarter turns clockwise
  final bool flipH;
  final bool flipV;
  final Rect crop; // 0..1 of the rotated image
  final double brightness; // -0.5..0.5
  final double contrast; // 0.5..1.5
  const _Edit({
    this.turns = 0,
    this.flipH = false,
    this.flipV = false,
    this.crop = const Rect.fromLTWH(0, 0, 1, 1),
    this.brightness = 0,
    this.contrast = 1,
  });
}

Uint8List? _apply((Uint8List, _Edit) job) {
  final (bytes, e) = job;
  var im = img.decodeImage(bytes);
  if (im == null) return null;
  im = img.bakeOrientation(im);
  if (e.turns % 4 != 0) im = img.copyRotate(im, angle: 90 * (e.turns % 4));
  if (e.flipH) im = img.flipHorizontal(im);
  if (e.flipV) im = img.flipVertical(im);
  final c = e.crop;
  if (c != const Rect.fromLTWH(0, 0, 1, 1)) {
    final x = (c.left * im.width).round().clamp(0, im.width - 1);
    final y = (c.top * im.height).round().clamp(0, im.height - 1);
    final w = (c.width * im.width).round().clamp(1, im.width - x);
    final h = (c.height * im.height).round().clamp(1, im.height - y);
    im = img.copyCrop(im, x: x, y: y, width: w, height: h);
  }
  if (e.brightness != 0 || e.contrast != 1) {
    im = img.adjustColor(im, brightness: 1 + e.brightness, contrast: e.contrast);
  }
  if (im.width > 1600 || im.height > 1600) {
    im = im.width >= im.height ? img.copyResize(im, width: 1600) : img.copyResize(im, height: 1600);
  }
  return Uint8List.fromList(img.encodeJpg(im, quality: 80));
}

/// Rotation / flip only, for the live preview (crop is drawn on top).
Uint8List? _preview((Uint8List, _Edit) job) {
  final (bytes, e) = job;
  return _apply((bytes, _Edit(turns: e.turns, flipH: e.flipH, flipV: e.flipV, brightness: e.brightness, contrast: e.contrast)));
}

class _ImageEditor extends StatefulWidget {
  final Uint8List bytes;
  const _ImageEditor({required this.bytes});

  @override
  State<_ImageEditor> createState() => _ImageEditorState();
}

class _ImageEditorState extends State<_ImageEditor> {
  _Edit _e = const _Edit();
  Uint8List? _shown;
  Size? _shownSize;
  bool _busy = false;
  bool _cropMode = false;
  double? _aspect; // null = free

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() => _busy = true);
    final out = await compute(_preview, (widget.bytes, _e));
    if (!mounted) return;
    if (out != null) {
      final d = img.decodeJpg(out);
      _shownSize = d == null ? null : Size(d.width.toDouble(), d.height.toDouble());
    }
    setState(() {
      _shown = out;
      _busy = false;
    });
  }

  void _set(_Edit e, {bool rebuild = true}) {
    setState(() => _e = e);
    if (rebuild) _refresh();
  }

  _Edit _copy({int? turns, bool? flipH, bool? flipV, Rect? crop, double? brightness, double? contrast}) => _Edit(
    turns: turns ?? _e.turns,
    flipH: flipH ?? _e.flipH,
    flipV: flipV ?? _e.flipV,
    crop: crop ?? _e.crop,
    brightness: brightness ?? _e.brightness,
    contrast: contrast ?? _e.contrast,
  );

  void _setAspect(double? a) {
    setState(() => _aspect = a);
    if (a == null || _shownSize == null) return;
    // centered crop with that ratio
    final iw = _shownSize!.width, ih = _shownSize!.height;
    var w = 1.0, h = (iw / a) / ih;
    if (h > 1) {
      h = 1;
      w = (ih * a) / iw;
    }
    _set(_copy(crop: Rect.fromLTWH((1 - w) / 2, (1 - h) / 2, w, h)), rebuild: false);
  }

  Future<void> _done() async {
    setState(() => _busy = true);
    final out = await compute(_apply, (widget.bytes, _e));
    if (!mounted) return;
    Navigator.pop(context, out);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(context.t('edit_photo')),
        actions: [
          TextButton(
            onPressed: () => _set(const _Edit()),
            child: Text(context.t('reset'), style: const TextStyle(color: Colors.white70)),
          ),
          FilledButton.icon(
            onPressed: _busy ? null : _done,
            icon: const Icon(Icons.check_rounded),
            label: Text(context.t('done')),
          ),
          const Gap(8),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Center(
              child: _shown == null
                  ? const CircularProgressIndicator()
                  : LayoutBuilder(
                      builder: (context, box) {
                        final s = _shownSize ?? const Size(1, 1);
                        final scale = [box.maxWidth / s.width, box.maxHeight / s.height].reduce((a, b) => a < b ? a : b);
                        final w = s.width * scale, h = s.height * scale;
                        return InteractiveViewer(
                          panEnabled: !_cropMode,
                          scaleEnabled: !_cropMode,
                          maxScale: 5,
                          child: SizedBox(
                            width: w,
                            height: h,
                            child: Stack(
                              children: [
                                Positioned.fill(child: Image.memory(_shown!, fit: BoxFit.fill, gaplessPlayback: true)),
                                if (_cropMode || _e.crop != const Rect.fromLTWH(0, 0, 1, 1))
                                  Positioned.fill(
                                    child: _CropOverlay(
                                      rect: _e.crop,
                                      enabled: _cropMode,
                                      aspect: _aspect,
                                      onChanged: (r) => _set(_copy(crop: r), rebuild: false),
                                    ),
                                  ),
                                if (_busy) const Center(child: CircularProgressIndicator()),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ),
          Material(
            color: const Color(0xFF111111),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_cropMode)
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final (label, a) in [
                              (context.t('crop_free'), null),
                              ('1:1', 1.0),
                              ('4:3', 4 / 3),
                              ('3:4', 3 / 4),
                              ('16:9', 16 / 9),
                            ])
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 3),
                                child: ChoiceChip(label: Text(label), selected: _aspect == a, onSelected: (_) => _setAspect(a)),
                              ),
                          ],
                        ),
                      )
                    else ...[
                      _slider(Icons.wb_sunny_rounded, _e.brightness, -0.5, 0.5, (v) => _set(_copy(brightness: v), rebuild: false), _refresh),
                      _slider(Icons.contrast_rounded, _e.contrast, 0.5, 1.5, (v) => _set(_copy(contrast: v), rebuild: false), _refresh),
                    ],
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        _tool(Icons.crop_rounded, context.t('crop'), () => setState(() => _cropMode = !_cropMode), active: _cropMode, cs: cs),
                        _tool(Icons.rotate_left_rounded, context.t('rotate_left'), () => _set(_copy(turns: _e.turns + 3, crop: const Rect.fromLTWH(0, 0, 1, 1))), cs: cs),
                        _tool(Icons.rotate_right_rounded, context.t('rotate_right'), () => _set(_copy(turns: _e.turns + 1, crop: const Rect.fromLTWH(0, 0, 1, 1))), cs: cs),
                        _tool(Icons.flip_rounded, context.t('flip_h'), () => _set(_copy(flipH: !_e.flipH)), cs: cs),
                        _tool(Icons.flip_camera_android_rounded, context.t('flip_v'), () => _set(_copy(flipV: !_e.flipV)), cs: cs),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _slider(IconData icon, double v, double min, double max, ValueChanged<double> onChanged, VoidCallback onEnd) => Row(
    children: [
      Icon(icon, color: Colors.white70, size: 20),
      Expanded(child: Slider(value: v, min: min, max: max, onChanged: onChanged, onChangeEnd: (_) => onEnd())),
    ],
  );

  Widget _tool(IconData icon, String label, VoidCallback onTap, {bool active = false, required ColorScheme cs}) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(12),
    child: Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: active ? cs.primary : Colors.white),
          Text(label, style: TextStyle(color: active ? cs.primary : Colors.white70, fontSize: 11)),
        ],
      ),
    ),
  );
}

/// Darkens outside the crop box; drag inside to move, corners to resize.
class _CropOverlay extends StatelessWidget {
  final Rect rect;
  final bool enabled;
  /// width / height in pixels, or null for free.
  final double? aspect;
  final ValueChanged<Rect> onChanged;
  const _CropOverlay({required this.rect, required this.enabled, required this.onChanged, this.aspect});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final w = box.maxWidth, h = box.maxHeight;
      final r = Rect.fromLTWH(rect.left * w, rect.top * h, rect.width * w, rect.height * h);
      Rect norm(Rect x) {
        final l = x.left.clamp(0.0, w - 20), t = x.top.clamp(0.0, h - 20);
        final rw = x.width.clamp(20.0, w - l), rh = x.height.clamp(20.0, h - t);
        return Rect.fromLTWH(l / w, t / h, rw / w, rh / h);
      }

      void corner(Offset d, bool left, bool top) {
        var l = r.left, t = r.top, rr = r.right, b = r.bottom;
        if (left) {
          l += d.dx;
        } else {
          rr += d.dx;
        }
        if (top) {
          t += d.dy;
        } else {
          b += d.dy;
        }
        var nr = Rect.fromLTRB(l < rr - 20 ? l : rr - 20, t < b - 20 ? t : b - 20, rr, b);
        if (aspect != null) {
          final hh = nr.width / aspect!;
          nr = Rect.fromLTWH(nr.left, top ? nr.bottom - hh : nr.top, nr.width, hh);
        }
        onChanged(norm(nr));
      }

      Widget handle(bool left, bool top) => Positioned(
        left: (left ? r.left : r.right) - 14,
        top: (top ? r.top : r.bottom) - 14,
        child: GestureDetector(
          onPanUpdate: enabled ? (d) => corner(d.delta, left, top) : null,
          child: Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle, border: Border.all(color: Colors.black26)),
          ),
        ),
      );

      return Stack(
        children: [
          IgnorePointer(child: CustomPaint(size: Size(w, h), painter: _Shade(r))),
          Positioned.fromRect(
            rect: r,
            child: GestureDetector(
              onPanUpdate: enabled ? (d) => onChanged(norm(r.shift(d.delta))) : null,
              child: Container(decoration: BoxDecoration(border: Border.all(color: Colors.white, width: 2))),
            ),
          ),
          if (enabled) ...[handle(true, true), handle(false, true), handle(true, false), handle(false, false)],
        ],
      );
    },
  );
}

class _Shade extends CustomPainter {
  final Rect r;
  _Shade(this.r);
  @override
  void paint(Canvas c, Size s) {
    final p = Path()
      ..addRect(Offset.zero & s)
      ..addRect(r)
      ..fillType = PathFillType.evenOdd;
    c.drawPath(p, Paint()..color = Colors.black.withValues(alpha: 0.55));
  }

  @override
  bool shouldRepaint(_Shade o) => o.r != r;
}
