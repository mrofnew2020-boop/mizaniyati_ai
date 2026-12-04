import 'dart:ui';
import 'package:flutter/material.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/glass.dart';

BoxDecoration _glassDecoration(AppPalette p) => BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          p.glassBase.withOpacity(p.navFillTop),
          p.glassBase.withOpacity(p.navFillBottom),
        ],
      ),
      border: Border(
        top: BorderSide(color: p.navBorder, width: 1),
      ),
    );

class GlassBottomNav extends StatelessWidget {
  final int currentIndex; // -1 = لا تبويب مضاء
  final Function(int) onTap;
  final VoidCallback onAddTap;
  final bool pinned;
  final VoidCallback onHide;
  final VoidCallback onTogglePin;
  final VoidCallback onPinLongPress;

  const GlassBottomNav({
    super.key,
    required this.currentIndex,
    required this.onTap,
    required this.onAddTap,
    required this.pinned,
    required this.onHide,
    required this.onTogglePin,
    required this.onPinLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final bottomPadding = MediaQuery.of(context).padding.bottom;

    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: GlassStyle.blur, sigmaY: GlassStyle.blur),
        child: GestureDetector(
          // اسحب الشريط للأسفل لإخفائه (إلا إن كان مثبَّتاً)
          onVerticalDragEnd: (d) {
            if (!pinned && (d.primaryVelocity ?? 0) > 200) onHide();
          },
          child: Container(
            height: 94 + bottomPadding,
            padding: EdgeInsets.only(bottom: bottomPadding),
            decoration: _glassDecoration(p),
            child: Column(
              children: [
                _notch(p),
                Expanded(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _navItem(p, Icons.home_outlined, 'الرئيسية', 0),
                      _navItem(p, Icons.trending_up, 'الدخل', 1),
                      GestureDetector(
                        onTap: onAddTap,
                        child: Container(
                          width: 55,
                          height: 55,
                          decoration: BoxDecoration(
                            gradient: p.primaryGradient,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white.withOpacity(0.35)),
                            boxShadow: [
                              BoxShadow(
                                color: p.primaryPink.withOpacity(p.isLight ? 0.30 : 0.45),
                                blurRadius: 18,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: const Icon(Icons.add, color: Colors.white, size: 28),
                        ),
                      ),
                      _navItem(p, Icons.receipt_long_outlined, 'المصروفات', 2),
                      _navItem(p, Icons.analytics_outlined, 'التحليل', 3),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // الصف العلوي: سهم الإخفاء في الوسط وأيقونة التثبيت في الطرف
  Widget _notch(AppPalette p) {
    return SizedBox(
      height: 24,
      child: Stack(
        alignment: Alignment.center,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: pinned ? null : onHide,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 2),
              child: Icon(
                Icons.keyboard_arrow_down,
                size: 22,
                color: pinned ? p.textMuted.withOpacity(0.3) : p.textSecondary,
              ),
            ),
          ),
          PositionedDirectional(
            end: 10,
            top: 0,
            bottom: 0,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTogglePin,
              onLongPress: onPinLongPress,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Icon(
                  pinned ? Icons.push_pin : Icons.push_pin_outlined,
                  size: 16,
                  color: pinned ? p.primaryBlue : p.textMuted,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _navItem(AppPalette p, IconData icon, String label, int index) {
    final isSelected = currentIndex == index;
    final color = isSelected ? p.primaryBlue : p.textSecondary;
    return GestureDetector(
      onTap: () => onTap(index),
      behavior: HitTestBehavior.opaque,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, color: color, size: 24),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 10,
              fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

/// المقبض الزجاجي الرفيع الذي يبقى عند إخفاء الشريط: اضغط عليه أو اسحبه للأعلى.
class GlassNavHandle extends StatelessWidget {
  final VoidCallback onShow;
  const GlassNavHandle({super.key, required this.onShow});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final bottomPadding = MediaQuery.of(context).padding.bottom;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onShow,
      onVerticalDragEnd: (d) {
        if ((d.primaryVelocity ?? 0) < -150) onShow();
      },
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: GlassStyle.blur, sigmaY: GlassStyle.blur),
          child: Container(
            height: 28 + bottomPadding,
            padding: EdgeInsets.only(bottom: bottomPadding),
            decoration: _glassDecoration(p),
            child: Center(
              child: Container(
                width: 46,
                height: 5,
                decoration: BoxDecoration(
                  color: p.textMuted.withOpacity(0.65),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
