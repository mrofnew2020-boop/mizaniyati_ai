import 'dart:ui';

import 'package:flutter/material.dart';

import '../constants/app_colors.dart';

/// قيم التأثير الزجاجي في مكان واحد: غيّر الرقم هنا فيتغير في كل التطبيق.
class GlassStyle {
  GlassStyle._();

  // شفافية تعبئة البطاقة (أعلى → أسفل). كلما زادت ازداد الشعور بالزجاج.
  static const double fillTop = 0.16;
  static const double fillBottom = 0.04;

  // الإطار الرفيع حول البطاقة، وخط اللمعان على الحافة العليا
  static const double borderOpacity = 0.16;
  static const double shine = 0.35;

  // قوة التمويه الحقيقي (للأسطح الكبيرة فقط: القائمة والشريط وبطاقة الرئيسية)
  static const double blur = 18;
  static const double drawerBlur = 26;

  // شدة التوهجات الملونة في الخلفية
  static const double glowCyan = 0.50;
  static const double glowPink = 0.45;
  static const double glowViolet = 0.45;
}

/// الخلفية الموحدة: لون داكن + توهجات ناعمة، وهي التي تُظهر التأثير الزجاجي.
class GlassBackground extends StatelessWidget {
  final Widget child;
  const GlassBackground({super.key, required this.child});

  static const Color _violet = Color(0xFF7C5CFF);

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: AppColors.background),
        _glow(const Alignment(-1.15, -0.95), AppColors.primaryBlue, GlassStyle.glowCyan, 340),
        _glow(const Alignment(1.2, 0.2), AppColors.primaryPink, GlassStyle.glowPink, 360),
        _glow(const Alignment(-0.7, 1.2), _violet, GlassStyle.glowViolet, 340),
        child,
      ],
    );
  }

  Widget _glow(Alignment alignment, Color color, double opacity, double size) {
    return Align(
      alignment: alignment,
      child: IgnorePointer(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: [color.withOpacity(opacity), color.withOpacity(0)],
              stops: const [0, 0.65],
            ),
          ),
        ),
      ),
    );
  }
}

/// بطاقة زجاجية. [blur] = true يضيف تمويهاً حقيقياً (للأسطح الكبيرة فقط).
/// بدونه تُحاكي الزجاج بتدرج شبه شفاف وإطار ولمعان، وهو أخف على الأداء.
class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final double radius;
  final bool blur;
  final Color? tint; // لون خفيف للتعبئة (تنبيهات، إبراز)
  final Color? borderColor;
  final double? width;

  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin,
    this.radius = 20,
    this.blur = false,
    this.tint,
    this.borderColor,
    this.width,
  });

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(radius);
    final base = tint ?? Colors.white;
    final extraTop = tint == null ? 0.0 : 0.06;
    final extraBottom = tint == null ? 0.0 : 0.03;

    Widget surface = Container(
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: r,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            base.withOpacity(GlassStyle.fillTop + extraTop),
            base.withOpacity(GlassStyle.fillBottom + extraBottom),
          ],
        ),
        border: Border.all(
          color: borderColor ?? Colors.white.withOpacity(GlassStyle.borderOpacity),
        ),
      ),
      child: child,
    );

    // اللمعان: خط انعكاس رفيع على الحافة العليا
    surface = Stack(
      children: [
        surface,
        Positioned(
          top: 0,
          left: radius,
          right: radius,
          height: 1,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: [
                  Colors.white.withOpacity(0),
                  Colors.white.withOpacity(GlassStyle.shine),
                  Colors.white.withOpacity(0),
                ]),
              ),
            ),
          ),
        ),
      ],
    );

    if (blur) {
      surface = ClipRRect(
        borderRadius: r,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: GlassStyle.blur, sigmaY: GlassStyle.blur),
          child: surface,
        ),
      );
    }

    return Container(margin: margin, width: width, child: surface);
  }
}

/// مُنتقل الصفحات: يضع الخلفية الزجاجية خلف كل صفحة، فلا تتداخل الصفحتان أثناء الانتقال.
class GlassPageTransitionsBuilder extends PageTransitionsBuilder {
  const GlassPageTransitionsBuilder();

  static const PageTransitionsBuilder _inner = ZoomPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return _inner.buildTransitions<T>(
      route,
      context,
      animation,
      secondaryAnimation,
      GlassBackground(child: child),
    );
  }
}
