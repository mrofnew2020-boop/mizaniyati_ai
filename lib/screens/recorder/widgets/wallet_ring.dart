import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/utils/currency_formatter.dart';

/// حلقة عداد المحفظة: القوس الأزرق = الباقي، والزهري = المنصرف من المتاح.
class WalletRing extends StatelessWidget {
  final double available; // المتاح اليوم (رصيد أول اليوم + المضاف)
  final double spent; // المنصرف
  final double remaining; // الباقي
  final double size;

  const WalletRing({
    super.key,
    required this.available,
    required this.spent,
    required this.remaining,
    this.size = 150,
  });

  @override
  Widget build(BuildContext context) {
    final pal = context.palette;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size.square(size),
            painter: _WalletRingPainter(
              available: available,
              spent: spent,
              stroke: 14,
              palette: pal,
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('الباقي',
                  style: TextStyle(color: pal.textSecondary, fontSize: 12)),
              const SizedBox(height: 2),
              Text(
                CurrencyFormatter.formatShort(remaining),
                style: TextStyle(
                  color: remaining < -0.005 ? pal.danger : pal.textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _WalletRingPainter extends CustomPainter {
  final double available;
  final double spent;
  final double stroke;
  final AppPalette palette;

  _WalletRingPainter({
    required this.available,
    required this.spent,
    required this.stroke,
    required this.palette,
  });

  void _arc(Canvas canvas, Rect rect, double start, double sweep, Color color) {
    final glow = Paint()
      ..color = color.withOpacity(palette.ringGlow)
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12);
    canvas.drawArc(rect, start, sweep, false, glow);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, start, sweep, false, paint);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = (size.width - stroke) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final bg = Paint()
      ..color = palette.cardElevated
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    canvas.drawCircle(center, radius, bg);

    // لا رصيد متاح: حلقة حمراء كاملة إن كان هناك منصرف
    if (available <= 0.005) {
      if (spent > 0.005) {
        canvas.drawCircle(
            center,
            radius,
            Paint()
              ..color = palette.danger
              ..style = PaintingStyle.stroke
              ..strokeWidth = stroke);
      }
      return;
    }

    final spentRatio = (spent / available).clamp(0.0, 1.0);
    final remainingRatio = 1.0 - spentRatio;
    const startAngle = -math.pi / 2;
    final blueSweep = remainingRatio * 2 * math.pi;
    final pinkSweep = spentRatio * 2 * math.pi;

    if (blueSweep > 0.01) {
      _arc(canvas, rect, startAngle, blueSweep, palette.primaryBlue);
    }
    if (pinkSweep > 0.01) {
      final color = spent > available ? palette.danger : palette.primaryPink;
      _arc(canvas, rect, startAngle + blueSweep, pinkSweep, color);
    }
  }

  @override
  bool shouldRepaint(covariant _WalletRingPainter old) =>
      old.available != available ||
      old.spent != spent ||
      old.stroke != stroke ||
      old.palette != palette;
}
