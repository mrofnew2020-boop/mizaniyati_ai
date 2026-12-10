import '../../models/expense.dart';
import '../../models/expense_category.dart';
import '../../services/alerts_service.dart';
import '../constants/app_constants.dart';
import 'date_helper.dart';

/// نتيجة حساب الميزانية اليومية الآمنة.
class DailyBudgetInfo {
  /// الميزانية الحالية المعروضة: (صافي الفترة الآن) ÷ (الأيام المتبقية).
  final double budget;

  /// الأيام المتبقية (تشمل اليوم الحالي).
  final int remaining;

  /// إجمالي أيام الفترة.
  final int total;

  /// ميزانية بداية اليوم: ثابتة طوال اليوم ولا تتأثر بمصروف اليوم نفسه،
  /// وتتأثر بالدخل المضاف. هي الأساس الذي تُقاس عليه نسبة التنبيه.
  final double startOfDayBudget;

  /// إجمالي مصروف اليوم.
  final double spentToday;

  /// مبلغ محجوز لفواتير ثابتة (لها سقف) لم يُسجَّل فيها شيء هذه الفترة،
  /// وقد خُصم من الميزانية أعلاه.
  final double reserved;

  const DailyBudgetInfo({
    required this.budget,
    required this.remaining,
    required this.total,
    required this.startOfDayBudget,
    required this.spentToday,
    this.reserved = 0,
  });

  /// نسبة ما صُرف اليوم من ميزانية بداية اليوم (0 إذا لا توجد ميزانية).
  double get ratio => startOfDayBudget > 0 ? spentToday / startOfDayBudget : 0;
}

class DailyBudgetCalculator {
  DailyBudgetCalculator._();

  /// مجموع مصروفات يوم محدد من قائمة مصروفات الفترة.
  static double spentOn(Iterable<Expense> expenses, DateTime day) {
    final key = DateHelper.toDbDate(day);
    double sum = 0;
    for (final e in expenses) {
      if (e.date == key) sum += e.amount;
    }
    return sum;
  }

  /// حجز الفواتير الثابتة المتبقية: لكل تصنيف ثابت له سقف ولم تُسجَّل فيه
  /// أي دفعة هذه الفترة يُحجز سقفه كاملاً، وأي دفعة تعني أنه دُفع فلا يُحجز له شيء.
  /// يرجع قيمتين: الآن، وعند بداية اليوم (لتبقى ميزانية بداية اليوم ثابتة
  /// طوال اليوم ولا تتأثر بدفعة تُسجَّل اليوم).
  static ({double now, double atDayStart}) fixedReserves(
    Iterable<ExpenseCategory> categories,
    Iterable<Expense> expenses,
    DateTime today,
  ) {
    final todayKey = DateHelper.toDbDate(today);
    final paidNow = <int>{};
    final paidBefore = <int>{};
    for (final e in expenses) {
      final id = e.categoryId;
      if (id == null || e.amount <= 0) continue;
      paidNow.add(id);
      if (e.date != todayKey) paidBefore.add(id);
    }
    double now = 0;
    double start = 0;
    for (final c in categories) {
      final id = c.id;
      if (id == null || c.archived || !c.isFixed || !c.hasCap) continue;
      if (!paidNow.contains(id)) now += c.cap!;
      if (!paidBefore.contains(id)) start += c.cap!;
    }
    return (now: now, atDayStart: start);
  }

  /// يرجع null إذا تعذّر الحساب (الوضع القديم عند عدم وجود دخل ثابت).
  static DailyBudgetInfo? compute({
    required int payDay,
    required bool untilPeriodEnd,
    required double income,
    required double periodExpense,
    required double spentToday,
    DateTime? firstFixedDate, // للوضع القديم فقط
    DateTime? now,
    double reservedNow = 0, // فواتير ثابتة لم تُدفع (الآن)
    double reservedAtDayStart = 0, // نفسها عند بداية اليوم
  }) {
    final n = now ?? DateTime.now();
    final net = income - periodExpense - reservedNow;
    // صافي الفترة قبل مصروف اليوم
    final netAtDayStart =
        income - (periodExpense - spentToday) - reservedAtDayStart;

    if (untilPeriodEnd) {
      final today = DateTime.utc(n.year, n.month, n.day);
      final (ps, pe) = DateHelper.currentPeriod(payDay, ref: n);
      final start = DateTime.utc(ps.year, ps.month, ps.day);
      final end = DateTime.utc(pe.year, pe.month, pe.day);
      int remaining = end.difference(today).inDays + 1; // يشمل اليوم الحالي
      if (remaining < 1) remaining = 1;
      final total = end.difference(start).inDays + 1;
      return DailyBudgetInfo(
        budget: net / remaining,
        remaining: remaining,
        total: total,
        startOfDayBudget: netAtDayStart / remaining,
        spentToday: spentToday,
        reserved: reservedNow,
      );
    }

    final first = firstFixedDate;
    if (first == null) return null;
    int remaining = 30 - n.difference(first).inDays;
    if (remaining <= 0) remaining = 1;
    return DailyBudgetInfo(
      budget: net / remaining,
      remaining: remaining,
      total: 30,
      startOfDayBudget: netAtDayStart / remaining,
      spentToday: spentToday,
      reserved: reservedNow,
    );
  }

  /// حالة الشريط اليومي في الرئيسية: 0 = أخضر (< 75%)، 1 = أصفر (< 100%)، 2 = أحمر.
  /// منفصلة عن مستوى التنبيه (90% / 100%) ولا تغيّره.
  static const double bandWarnRatio = 0.75;

  static int band(DailyBudgetInfo? info) {
    if (info == null || info.spentToday <= 0) return 0;
    if (info.startOfDayBudget <= 0) return 2;
    final r = info.ratio;
    if (r >= 1.0) return 2;
    if (r >= bandWarnRatio) return 1;
    return 0;
  }

  /// مستوى التنبيه اليومي: 0 = لا تنبيه، 1 = تحذير (≥ 90%)، 2 = خطر (≥ 100%).
  static int level(DailyBudgetInfo? info) {
    if (info == null || info.spentToday <= 0) return 0;
    if (info.startOfDayBudget <= 0) return 2;
    final r = info.ratio;
    if (r >= 1.0) return 2;
    if (r >= AppConstants.dailyBudgetAlertRatio) return 1;
    return 0;
  }

  /// تنبيه الميزانية اليومية، أو null إذا لم يُبلغ الحد.
  static AlertItem? alert(DailyBudgetInfo? info) {
    final lvl = level(info);
    if (info == null || lvl == 0) return null;
    final spent = info.spentToday.toStringAsFixed(0);

    if (info.startOfDayBudget <= 0) {
      return AlertItem(
        title: 'لا توجد ميزانية آمنة اليوم',
        message: 'صرفت $spent ج.م اليوم بينما رصيد الفترة لا يسمح بميزانية يومية.',
        severity: AlertSeverity.danger,
        key: 'daily_budget',
        type: 'daily_budget',
      );
    }

    final cap = info.startOfDayBudget.toStringAsFixed(0);
    final pct = (info.ratio * 100).toStringAsFixed(0);
    if (lvl == 2) {
      return AlertItem(
        title: 'تجاوزت الميزانية اليومية الآمنة',
        message: 'صرفت $spent من $cap ج.م اليوم ($pct%).',
        severity: AlertSeverity.danger,
        key: 'daily_budget',
        type: 'daily_budget',
      );
    }
    return AlertItem(
      title: 'اقتربت من الميزانية اليومية الآمنة',
      message: 'صرفت $spent من $cap ج.م اليوم ($pct%). '
          'المتبقي: ${(info.startOfDayBudget - info.spentToday).toStringAsFixed(0)} ج.م',
      severity: AlertSeverity.warning,
      key: 'daily_budget',
      type: 'daily_budget',
    );
  }
}
