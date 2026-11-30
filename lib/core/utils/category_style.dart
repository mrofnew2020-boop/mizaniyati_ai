import 'package:flutter/material.dart';

import '../../models/expense_category.dart';
import '../../providers/category_provider.dart';

/// الأيقونات المتاحة للتصنيفات (بالاسم المخزَّن في قاعدة البيانات).
const List<String> kCategoryIconOptions = [
  'restaurant', 'shopping_basket', 'directions_car', 'receipt_long',
  'home', 'bolt', 'local_fire_department', 'water_drop', 'wifi',
  'medical_services', 'school', 'movie', 'checkroom', 'more_horiz',
  'pets', 'sports_esports', 'flight', 'card_giftcard',
];

IconData categoryIconFrom(String n) => switch (n) {
      'restaurant' => Icons.restaurant,
      'shopping_basket' => Icons.shopping_basket,
      'directions_car' => Icons.directions_car,
      'receipt_long' => Icons.receipt_long,
      'home' => Icons.home,
      'bolt' => Icons.bolt,
      'local_fire_department' => Icons.local_fire_department,
      'water_drop' => Icons.water_drop,
      'wifi' => Icons.wifi,
      'medical_services' => Icons.medical_services,
      'school' => Icons.school,
      'movie' => Icons.movie,
      'checkroom' => Icons.checkroom,
      'pets' => Icons.pets,
      'sports_esports' => Icons.sports_esports,
      'flight' => Icons.flight,
      'card_giftcard' => Icons.card_giftcard,
      _ => Icons.more_horiz,
    };

/// ألوان التصنيفات المتاحة (ARGB).
const List<int> kCategoryColorOptions = [
  0xFFE57373, // أحمر هادئ
  0xFFFF8A65, // برتقالي
  0xFFFFB74D, // كهرماني
  0xFFFFD54F, // أصفر
  0xFF81C784, // أخضر
  0xFF4DB6AC, // فيروزي
  0xFF4FC3F7, // أزرق فاتح
  0xFF7986CB, // نيلي
  0xFFBA68C8, // بنفسجي
  0xFFF06292, // وردي
  0xFF90A4AE, // رمادي مزرق
];

/// أيقونة ولون تصنيف: اللون المختار إن وُجد، وإلا لون ثابت يُشتق من التصنيف.
class CategoryStyle {
  final IconData icon;
  final Color color;
  const CategoryStyle(this.icon, this.color);

  /// يحوّل نص اللون المخزَّن (hex) إلى Color، أو null إن لم يصلح.
  static Color? colorFromHex(String? hex) {
    if (hex == null || hex.isEmpty) return null;
    final v = int.tryParse(hex.replaceAll('#', ''), radix: 16);
    if (v == null) return null;
    return Color(hex.replaceAll('#', '').length <= 6 ? (0xFF000000 | v) : v);
  }

  /// نص اللون المخزَّن للون من القائمة المتاحة.
  static String hexOf(int argb) => argb.toRadixString(16).padLeft(8, '0');

  static int _stable(String s) {
    var h = 0;
    for (final u in s.codeUnits) {
      h = (h * 31 + u) & 0x7fffffff;
    }
    return h;
  }

  static Color _auto({int? id, required String name}) {
    final seed = id ?? _stable(name);
    return Color(kCategoryColorOptions[seed % kCategoryColorOptions.length]);
  }

  static CategoryStyle ofCategory(ExpenseCategory c) => CategoryStyle(
        categoryIconFrom(c.icon),
        colorFromHex(c.color) ?? _auto(id: c.id, name: c.name),
      );

  /// يحدد أيقونة ولون عملية مصروف من تصنيفها، ويرجع أيقونة ولوناً
  /// محايدين إن كان التصنيف محذوفاً.
  static CategoryStyle resolve(CategoryProvider cp,
      {int? categoryId, required String fallbackName}) {
    final c = cp.byId(categoryId);
    if (c != null) return ofCategory(c);
    return CategoryStyle(Icons.more_horiz, _auto(name: fallbackName));
  }
}
