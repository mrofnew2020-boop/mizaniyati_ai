import '../models/expense_category.dart';

class ExpenseCategorySuggester {
  ExpenseCategorySuggester._();

  static const Map<String, List<String>> _keywordsByCategory = {
    'مواصلات': [
      'تكاسي', 'تكسي', 'تاكسي', 'اوبر', 'أوبر', 'كريم',
      'بنزين', 'مواصلات', 'باص', 'أتوبيس', 'اتوبيس',
    ],
    'طعام': [
      'مطعم', 'اكل', 'أكل', 'غداء', 'عشاء', 'فطور', 'وجبة',
    ],
    'بقالة': [
      'بقالة', 'سوبر ماركت', 'سوبرماركت', 'تموين',
    ],
    'فواتير': [
      'فاتورة', 'فاتوره', 'كهرباء', 'مياه', 'إنترنت', 'انترنت',
    ],
    'صحة': [
      'صيدلية', 'دواء', 'دوا', 'طبيب', 'دكتور', 'مستشفى',
    ],
    'تعليم': [
      'مدرسة', 'مدرسه', 'جامعة', 'جامعه', 'درس', 'كتب', 'دراسة',
    ],
    'ملابس': [
      'ملابس', 'قميص', 'بنطلون', 'حذاء', 'جزمة',
    ],
    'ترفيه': [
      'سينما', 'لعبة', 'العاب', 'ألعاب', 'ترفيه',
    ],
  };

  static int? suggestCategoryId({
    required String note,
    required List<ExpenseCategory> categories,
  }) {
    final normalizedNote = note.trim().toLowerCase();
    if (normalizedNote.isEmpty) return null;

    for (final entry in _keywordsByCategory.entries) {
      final hasKeyword = entry.value.any(
        (keyword) => normalizedNote.contains(keyword.toLowerCase()),
      );

      if (!hasKeyword) continue;

      final matches = categories.where(
        (category) => category.name.trim() == entry.key,
      );

      if (matches.isNotEmpty) return matches.first.id;
    }

    return null;
  }
}
