import 'dart:ui';
import 'package:flutter/material.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/glass.dart';

class GlassBottomNav extends StatelessWidget {
  final int currentIndex;
  final Function(int) onTap;
  final VoidCallback onAddTap;

  const GlassBottomNav({
    super.key,
    required this.currentIndex,
    required this.onTap,
    required this.onAddTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final bottomPadding = MediaQuery.of(context).padding.bottom;

    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: GlassStyle.blur, sigmaY: GlassStyle.blur),
        child: Container(
          height: 74 + bottomPadding,
          padding: EdgeInsets.only(bottom: bottomPadding, top: 6),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                p.glassBase.withOpacity(p.navFillTop),
                p.glassBase.withOpacity(p.navFillBottom),
              ],
            ),
            border: Border(
              top: BorderSide(
                color: p.navBorder,
                width: 1,
              ),
            ),
          ),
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
