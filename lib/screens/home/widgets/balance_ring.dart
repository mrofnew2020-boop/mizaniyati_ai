import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/utils/currency_formatter.dart';

class BalanceRing extends StatelessWidget {
  final double income;
  final double expense;
  final double size;

  const BalanceRing({
    super.key, required this.income, required this.expense, this.size = 260,
  });

  @override
  Widget build(BuildContext context) {
    final net = income - expense;
    final hasIncome = income > 0;
    
    // حساب النسبة الطبيعية
    final ratio = hasIncome ? (expense / income).clamp(0.0, 1.0) : 0.0;
    
    // إذا كان هناك دخل ولكن لا يوجد مصروفات، نعرض نقطة صغيرة جداً لظهور الشريط الملون
    final visualRatio = (ratio == 0 && hasIncome) ? 0.02 : ratio;
    
    final percent = (ratio * 100).toStringAsFixed(0);

    return SizedBox(
      width: size, height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size.square(size),
            painter: _RingPainter(ratio: visualRatio, stroke: 20),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('الصافي',
                style: TextStyle(color: AppColors.textSecondary,
                  fontSize: 13, fontWeight: FontWeight.w500)),
              const SizedBox(height: 4),
              Text(
                CurrencyFormatter.formatShort(net),
                style: TextStyle(
                  color: net < 0 ? AppColors.primaryPink : AppColors.textPrimary,
                  fontSize: 26, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.primaryPink.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(20)),
                child: Text('$percent% من الدخل',
                  textDirection: TextDirection.rtl,
                  style: const TextStyle(color: AppColors.primaryPink,
                    fontSize: 11, fontWeight: FontWeight.w600)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double ratio;
  final double stroke;
  _RingPainter({required this.ratio, required this.stroke});

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = (size.width - stroke) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    // رسم الخلفية الرمادية
    final bgPaint = Paint()
      ..color = AppColors.cardElevated
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    canvas.drawCircle(center, radius, bgPaint);

    // إذا كانت النسبة صفر (ولا يوجد دخل)، لا نرسم القوس
    if (ratio <= 0) return;

    // رسم القوس الملون
    final sweep = ratio * 2 * math.pi;
    const gradient = SweepGradient(
      colors: [AppColors.primaryBlue, AppColors.primaryPink],
      stops: [0.0, 1.0],
      transform: GradientRotation(-math.pi / 2));
    final fgPaint = Paint()
      ..shader = gradient.createShader(rect)
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, -math.pi / 2, sweep, false, fgPaint);
  }

  @override
  bool shouldRepaint(covariant _RingPainter oldDelegate) =>
      oldDelegate.ratio != ratio || oldDelegate.stroke != stroke;
}
