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

/// سطر في تفاصيل سيناريو «حسب وتيرتك» (تصنيف واحد).
class PaceRow {
  final String name;
  final bool isFixed; // تصنيف ثابت (إيجار، كهرباء...)
  final bool isOther; // تصنيفات مؤرشفة أو محذوفة أو بلا تصنيف
  final double? cap; // null = بلا سقف
  final double actual; // الفعلي حتى اليوم
  final double projected; // المتوقع في نهاية الفترة

  /// طريقة الاحتساب: fixed / pace / once / irregular / other
  final String mode;

  /// متوسط الفترات السابقة (للتصنيف غير المنتظم فقط)
  final double? history;

  /// تصنيف غير منتظم بلا فترات سابقة كافية، فيُحتسب الفعلي فقط
  final bool noHistory;

  const PaceRow({
    required this.name,
    required this.isFixed,
    required this.isOther,
    required this.cap,
    required this.actual,
    required this.projected,
    this.mode = 'pace',
    this.history,
    this.noHistory = false,
  });

  bool get hasCap => cap != null;

  /// المتوقع في نهاية الفترة يتجاوز السقف.
  bool get projectedOverCap => cap != null && projected > cap! + 0.005;
}

/// نتيجة سيناريو «حسب وتيرتك».
class PaceResult {
  final int totalDays; // عدد أيام الفترة
  final int elapsedDays; // الأيام المنقضية (تشمل اليوم)
  final double actualSoFar; // إجمالي ما صُرف فعلاً حتى اليوم
  final double projectedTotal; // إجمالي المتوقع في نهاية الفترة
  final double dailyRate; // معدل الصرف اليومي للتصنيفات المتغيرة
  final List<PaceRow> rows;

  const PaceResult({
    required this.totalDays,
    required this.elapsedDays,
    required this.actualSoFar,
    required this.projectedTotal,
    required this.dailyRate,
    required this.rows,
  });

  int get remainingDays => totalDays - elapsedDays;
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

  /// سيناريو «حسب وتيرتك»:
  /// - التصنيفات الثابتة: السقف إن وُجد (أو الفعلي إن تجاوزه)، فهي لا تتناسب مع الزمن.
  /// - التصنيفات المتغيرة بحسب «نوع الاحتساب»:
  ///   • pace (يتكرر بوتيرة): الفعلي حتى اليوم مُمدَّد بمعدله اليومي إلى نهاية الفترة.
  ///   • once (مرة واحدة): الفعلي كما هو، بلا تمديد.
  ///   • irregular (غير منتظم): الأكبر بين الفعلي ومتوسط الفترات السابقة.
  ///     وإن لم توجد فترات سابقة يُحتسب الفعلي فقط.
  /// - ما تبقى (مؤرشف/محذوف/بلا تصنيف): الفعلي كما هو.
  /// التصنيفان once وirregular لا يدخلان في المعدل اليومي.
  static PaceResult computePace({
    required List<ExpenseCategory> categories,
    required Map<int, double> categoryTotals,
    required double periodExpenseTotal,
    required DateTime periodStart,
    required DateTime periodEnd,
    required DateTime today,
    Map<int, double> historyAvg = const {},
    int historyPeriods = 0,
  }) {
    // نحسب بتواريخ UTC حتى لا يتأثر عدد الأيام بتغيير التوقيت الصيفي
    final start = DateTime.utc(periodStart.year, periodStart.month, periodStart.day);
    final end = DateTime.utc(periodEnd.year, periodEnd.month, periodEnd.day);
    final now = DateTime.utc(today.year, today.month, today.day);

    var totalDays = end.difference(start).inDays + 1;
    if (totalDays < 1) totalDays = 1;
    var elapsed = now.difference(start).inDays + 1;
    if (elapsed < 1) elapsed = 1;
    if (elapsed > totalDays) elapsed = totalDays;
    final factor = totalDays / elapsed;

    final rows = <PaceRow>[];
    double projectedTotal = 0;
    double variableActual = 0;
    double activeActual = 0;

    for (final cat in categories) {
      final id = cat.id;
      final actual = id == null ? 0.0 : (categoryTotals[id] ?? 0.0);
      activeActual += actual;
      final cap = cat.hasCap ? cat.cap : null;

      double projected;
      String mode;
      double? history;
      var noHistory = false;
      if (cat.isFixed) {
        if (cap == null && actual <= 0) continue;
        projected = cap == null ? actual : (actual > cap ? actual : cap);
        mode = 'fixed';
      } else if (cat.paceMode == 'once') {
        if (actual <= 0) continue;
        projected = actual;
        mode = 'once';
      } else if (cat.paceMode == 'irregular') {
        if (historyPeriods > 0 && id != null) {
          history = historyAvg[id] ?? 0;
        } else {
          noHistory = true;
        }
        final h = history ?? 0;
        projected = actual > h ? actual : h;
        if (projected <= 0) continue;
        mode = 'irregular';
      } else {
        if (actual <= 0) continue;
        projected = actual * factor;
        variableActual += actual;
        mode = 'pace';
      }

      projectedTotal += projected;
      rows.add(PaceRow(
        name: cat.name,
        isFixed: cat.isFixed,
        isOther: false,
        cap: cap,
        actual: actual,
        projected: projected,
        mode: mode,
        history: history,
        noHistory: noHistory,
      ));
    }

    final leftover = periodExpenseTotal - activeActual;
    if (leftover > 0.005) {
      projectedTotal += leftover;
      rows.add(PaceRow(
        name: 'تصنيفات مؤرشفة أو أخرى',
        isFixed: false,
        isOther: true,
        cap: null,
        actual: leftover,
        projected: leftover,
        mode: 'other',
      ));
    }

    rows.sort((a, b) => b.projected.compareTo(a.projected));

    return PaceResult(
      totalDays: totalDays,
      elapsedDays: elapsed,
      actualSoFar: periodExpenseTotal,
      projectedTotal: projectedTotal,
      dailyRate: variableActual / elapsed,
      rows: rows,
    );
  }
}
