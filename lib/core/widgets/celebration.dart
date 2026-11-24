import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Light confetti + a short message on top of everything (root overlay), so it
/// survives the page closing right after a save. Skipped when the system asks
/// for reduced motion. No packages, no image files.
void celebrate(BuildContext context, String message, {IconData icon = Icons.celebration_rounded}) {
  if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return;
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  late OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _Celebration(
      message: message,
      icon: icon,
      onDone: () {
        if (entry.mounted) entry.remove();
      },
    ),
  );
  overlay.insert(entry);
}

class _Celebration extends StatefulWidget {
  final String message;
  final IconData icon;
  final VoidCallback onDone;
  const _Celebration({required this.message, required this.icon, required this.onDone});

  @override
  State<_Celebration> createState() => _CelebrationState();
}

class _Piece {
  final double x, delay, speed, size, spin, drift;
  final Color color;
  final bool round;
  _Piece(math.Random r)
      : x = r.nextDouble(),
        delay = r.nextDouble() * 0.25,
        speed = 0.7 + r.nextDouble() * 0.6,
        size = 6 + r.nextDouble() * 7,
        spin = (r.nextDouble() - 0.5) * 14,
        drift = (r.nextDouble() - 0.5) * 0.25,
        color = ItemPalette.colors[r.nextInt(ItemPalette.colors.length)],
        round = r.nextBool();
}

class _CelebrationState extends State<_Celebration> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  )..forward().whenComplete(widget.onDone);
  final _pieces = List.generate(90, (_) => _Piece(math.Random()));

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = _c.value;
          final fade = t < 0.8 ? 1.0 : (1 - (t - 0.8) / 0.2);
          final pop = Curves.elasticOut.transform((t * 2.2).clamp(0.0, 1.0));
          return Opacity(
            opacity: fade.clamp(0.0, 1.0),
            child: Stack(
              children: [
                Positioned.fill(child: CustomPaint(painter: _ConfettiPainter(_pieces, t))),
                Center(
                  child: Transform.scale(
                    scale: 0.6 + 0.4 * pop,
                    child: Material(
                      elevation: 8,
                      borderRadius: BorderRadius.circular(22),
                      color: cs.primary,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(widget.icon, color: cs.onPrimary, size: 30),
                            const SizedBox(width: 12),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 260),
                              child: Text(
                                widget.message,
                                style: TextStyle(
                                  color: cs.onPrimary,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _ConfettiPainter extends CustomPainter {
  final List<_Piece> pieces;
  final double t;
  _ConfettiPainter(this.pieces, this.t);

  @override
  void paint(Canvas canvas, Size s) {
    final paint = Paint();
    for (final p in pieces) {
      final local = ((t - p.delay) / (1 - p.delay)).clamp(0.0, 1.0);
      if (local <= 0) continue;
      final y = -20 + local * p.speed * (s.height + 60);
      final x = (p.x + p.drift * local + 0.03 * math.sin(local * 12 + p.spin)) * s.width;
      paint.color = p.color;
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(local * p.spin);
      if (p.round) {
        canvas.drawCircle(Offset.zero, p.size / 2.2, paint);
      } else {
        canvas.drawRect(Rect.fromCenter(center: Offset.zero, width: p.size, height: p.size * 0.45), paint);
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _ConfettiPainter o) => o.t != t;
}
