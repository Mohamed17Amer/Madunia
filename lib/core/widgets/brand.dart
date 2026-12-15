import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../router/nav.dart';
import '../utils/launch.dart';

/// Developer brand, same as the other Amer And Mannona apps.
class Brand {
  Brand._();
  static const name = 'Amer And Mannona Apps';
  static const phone = '+201011245647';
  static const footer = '$name · $phone';
  static const gold = Color(0xFFB8935A);

  /// WhatsApp to the dev team with the fixed greeting.
  static Future<bool> contact() =>
      Launch.whatsapp(phone, 'أهلاً فريق تطوير مديونية');
}

/// "AM" vector mark drawn with CustomPaint (sharp at any size, no image files).
class AmBrandMark extends StatelessWidget {
  final double size;
  const AmBrandMark({super.key, this.size = 40});

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _AmPainter(Theme.of(context).colorScheme.primary, Brand.gold),
  );
}

class _AmPainter extends CustomPainter {
  final Color bg;
  final Color accent;
  _AmPainter(this.bg, this.accent);

  @override
  void paint(Canvas c, Size s) {
    final w = s.width;
    c.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & s, Radius.circular(w * 0.26)),
      Paint()..color = bg,
    );
    // gold base line
    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.18, w * 0.70, w * 0.64, w * 0.07),
        Radius.circular(w * 0.04),
      ),
      Paint()..color = accent,
    );
    final stroke = Paint()
      ..color = Colors.white
      ..strokeWidth = w * 0.075
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final am = Path()
      // A
      ..moveTo(w * 0.18, w * 0.58)
      ..lineTo(w * 0.31, w * 0.24)
      ..lineTo(w * 0.44, w * 0.58)
      ..moveTo(w * 0.235, w * 0.46)
      ..lineTo(w * 0.385, w * 0.46)
      // M
      ..moveTo(w * 0.54, w * 0.58)
      ..lineTo(w * 0.54, w * 0.24)
      ..lineTo(w * 0.68, w * 0.45)
      ..lineTo(w * 0.82, w * 0.24)
      ..lineTo(w * 0.82, w * 0.58);
    c.drawPath(am, stroke);
  }

  @override
  bool shouldRepaint(covariant _AmPainter o) => o.bg != bg || o.accent != accent;
}

/// "Powered by Amer And Mannona Apps". Tap = the development team page.
class PoweredBy extends StatelessWidget {
  final bool compact; // mark only (narrow side rail)
  const PoweredBy({super.key, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final hint = Theme.of(context).colorScheme.onSurfaceVariant;
    return Tooltip(
      message: Brand.footer,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => GoRouter.of(context).open('/developers'),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: compact
              ? const AmBrandMark(size: 26)
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const AmBrandMark(size: 18),
                    const SizedBox(width: 6),
                    Text(
                      'Powered by ${Brand.name}',
                      textDirection: TextDirection.ltr,
                      style: TextStyle(fontSize: 11, color: hint, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
