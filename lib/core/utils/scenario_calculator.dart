import '../../models/expense_category.dart';

/// سطر في تفاصيل السيناريو الثاني (تصنيف واحد).
class ScenarioRow {
  final String name;
  final double? cap; // null = بلا سقف
  final double actual; // المصروف الفعلي في الفترة
  final double counted; // المبلغ المحتسب في السيناريو
  final bool isOther; // تصنيفات مؤرشفة أو محذوفة أو بلا تصنيف

  const ScenarioRow({
    required this.name,
    required this.cap,
    required this.actual,
    required this.counted,
    this.isOther = false,
  });

  bool get hasCap => cap != null;
  bool get overCap => cap != null && actual > cap!;
}

/// نتيجة السيناريو الثاني: السقوف + الفعلي.
class ScenarioResult {
  /// مجموع السقوف المحجوزة كاملة (وهو نفسه إجمالي السيناريو الأول).
  final double reservedCaps;

  /// مجموع ما زاد عن السقوف فعلاً.
  final double overruns;

  /// المصروفات الفعلية في التصنيفات التي بلا سقف.
  final double uncapped;

  final List<ScenarioRow> rows;

  const ScenarioResult({
    required this.reservedCaps,
    required this.overruns,
    required this.uncapped,
    required this.rows,
  });

  /// إجمالي المصروفات المحتسبة في السيناريو الثاني.
  double get planned => reservedCaps + overruns + uncapped;
}

class ScenarioCalculator {
  ScenarioCalculator._();

  /// لكل تصنيف له سقف: يُحتسب الأكبر بين السقف والفعلي.
  /// لكل تصنيف بلا سقف: يُحتسب الفعلي إن وُجد.
  /// ما تبقى من إجمالي المصروفات (تصنيفات مؤرشفة/محذوفة/بلا تصنيف)
  /// يُضاف كسطر «أخرى» حتى يطابق المجموع شاشة المصروفات.
  static ScenarioResult compute({
    required List<ExpenseCategory> categories,
    required Map<int, double> categoryTotals,
    required double periodExpenseTotal,
  }) {
    final rows = <ScenarioRow>[];
    double reserved = 0;
    double overruns = 0;
    double uncapped = 0;
    double activeActual = 0;

    for (final cat in categories) {
      final id = cat.id;
      final actual = id == null ? 0.0 : (categoryTotals[id] ?? 0.0);
      activeActual += actual;

      if (cat.hasCap) {
        final cap = cat.cap!;
        reserved += cap;
        if (actual > cap) overruns += actual - cap;
        rows.add(ScenarioRow(
          name: cat.name,
          cap: cap,
          actual: actual,
          counted: actual > cap ? actual : cap,
        ));
      } else if (actual > 0) {
        uncapped += actual;
        rows.add(ScenarioRow(
          name: cat.name,
          cap: null,
          actual: actual,
          counted: actual,
        ));
      }
    }

    final leftover = periodExpenseTotal - activeActual;
    if (leftover > 0.005) {
      uncapped += leftover;
      rows.add(ScenarioRow(
        name: 'تصنيفات مؤرشفة أو أخرى',
        cap: null,
        actual: leftover,
        counted: leftover,
        isOther: true,
      ));
    }

    // الأعلى سقفاً أولاً، ثم التصنيفات بلا سقف، وكل مجموعة بالأكبر مبلغاً
    rows.sort((a, b) {
      final ga = a.hasCap ? 0 : 1;
      final gb = b.hasCap ? 0 : 1;
      if (ga != gb) return ga.compareTo(gb);
      return b.counted.compareTo(a.counted);
    });

    return ScenarioResult(
      reservedCaps: reserved,
      overruns: overruns,
      uncapped: uncapped,
      rows: rows,
    );
  }
}
