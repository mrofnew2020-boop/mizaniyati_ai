import 'dart:ui';

import 'package:flutter/material.dart';

import 'app_palette.dart';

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

/// الخلفية الموحدة: لون الأرضية + توهجات ناعمة، وهي التي تُظهر التأثير الزجاجي.
class GlassBackground extends StatelessWidget {
  final Widget child;
  const GlassBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: p.background),
        _glow(const Alignment(-1.15, -0.95), p.glowColors[0], p.glowOpacities[0], 340),
        _glow(const Alignment(1.2, 0.2), p.glowColors[1], p.glowOpacities[1], 360),
        _glow(const Alignment(-0.7, 1.2), p.glowColors[2], p.glowOpacities[2], 340),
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
    final p = context.palette;
    final r = BorderRadius.circular(radius);
    final base = tint ?? p.glassBase;
    final fillTop = tint == null ? p.glassFillTop : p.tintFillTop;
    final fillBottom = tint == null ? p.glassFillBottom : p.tintFillBottom;

    Widget surface = Container(
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: r,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            base.withOpacity(fillTop),
            base.withOpacity(fillBottom),
          ],
        ),
        border: Border.all(
          color: borderColor ?? p.glassBorder,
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
                  Colors.white.withOpacity(p.glassShine),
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

    return Container(
      margin: margin,
      width: width,
      decoration: (tint == null && p.glassShadows.isNotEmpty)
          ? BoxDecoration(borderRadius: r, boxShadow: p.glassShadows)
          : null,
      child: surface,
    );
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
