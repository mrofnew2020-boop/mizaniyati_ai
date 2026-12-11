import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_palette.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/utils/date_helper.dart';
import '../../core/utils/scenario_calculator.dart';
import '../../models/expense_category.dart';
import '../../providers/app_state.dart';
import '../../providers/category_provider.dart';
import '../../providers/expense_provider.dart';
import '../../providers/income_provider.dart';

class ScenariosScreen extends StatefulWidget {
  const ScenariosScreen({super.key});

  @override
  State<ScenariosScreen> createState() => _ScenariosScreenState();
}

class _ScenariosScreenState extends State<ScenariosScreen> {
  // لوحة الألوان الحالية حسب المظهر المختار
  AppPalette get pal => context.palette;
  // 0: السقوف فقط، 1: السقوف + الفعلي، 2: حسب وتيرتك
  int _mode = 0;

  @override
  Widget build(BuildContext context) {
    final income = context.watch<IncomeProvider>().periodTotal;
    final categories = context.watch<CategoryProvider>().categories;
    final expense = context.watch<ExpenseProvider>();
    final payDay = context.watch<AppState>().payDay;

    final result = ScenarioCalculator.compute(
      categories: categories,
      categoryTotals: expense.categoryTotals,
      periodExpenseTotal: expense.periodTotal,
    );

    final (periodStart, periodEnd) = DateHelper.currentPeriod(payDay);
    final pace = ScenarioCalculator.computePace(
      categories: categories,
      categoryTotals: expense.categoryTotals,
      periodExpenseTotal: expense.periodTotal,
      periodStart: periodStart,
      periodEnd: periodEnd,
      today: DateTime.now(),
      historyAvg: expense.historyAvg,
      historyPeriods: expense.historyPeriods,
      expenses: expense.periodExpenses,
    );

    // السيناريو الأول: الدخل - مجموع السقوف
    final totalCaps = result.reservedCaps;
    // السيناريو الثاني: الدخل - (السقوف + التجاوزات + المصروفات بلا سقف)
    final planned = result.planned;

    final double shownTotal =
        _mode == 0 ? totalCaps : (_mode == 1 ? planned : pace.projectedTotal);
    final difference = income - shownTotal;
    final isSurplus = difference >= 0;
    final extra = planned - totalCaps;

    return Scaffold(
      appBar: AppBar(title: const Text('السيناريوهات')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _toggle(),
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: isSurplus
                      ? [pal.success.withOpacity(0.8), pal.primaryBlue]
                      : [pal.danger.withOpacity(0.8), pal.primaryPink],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(24),
                boxShadow: [
                  BoxShadow(
                    color: (isSurplus ? pal.success : pal.danger).withOpacity(0.3),
                    blurRadius: 20,
                    offset: const Offset(0, 10),
                  )
                ],
              ),
              child: Column(
                children: [
                  Text(
                    _heroTitle(isSurplus),
                    style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    CurrencyFormatter.formatShort(difference.abs()),
                    style: const TextStyle(color: Colors.white, fontSize: 36, fontWeight: FontWeight.w900),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _stat('الدخل الفعلي', income),
                      _stat(_totalLabel(), shownTotal),
                    ],
                  ),
                ],
              ),
            ),
            if (_mode == 1) ...[
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(child: _miniStat('سقوف محجوزة', CurrencyFormatter.formatShort(result.reservedCaps), pal.primaryBlue)),
                  const SizedBox(width: 8),
                  Expanded(child: _miniStat('تجاوزات', CurrencyFormatter.formatShort(result.overruns), pal.danger)),
                  const SizedBox(width: 8),
                  Expanded(child: _miniStat('بلا سقف', CurrencyFormatter.formatShort(result.uncapped), pal.warning)),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                extra > 0.005
                    ? 'النتيجة أقل من السيناريو الأول بمقدار ${CurrencyFormatter.formatShort(extra)} بسبب التجاوزات والمصروفات التي بلا سقف.'
                    : 'النتيجة مطابقة للسيناريو الأول: لا توجد تجاوزات ولا مصروفات بلا سقف.',
                style: TextStyle(color: pal.textSecondary, fontSize: 12, height: 1.6),
              ),
            ],
            if (_mode == 2) ...[
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(child: _miniStat('صُرف حتى الآن', CurrencyFormatter.formatShort(pace.actualSoFar), pal.primaryBlue)),
                  const SizedBox(width: 8),
                  Expanded(child: _miniStat('المعدل اليومي', CurrencyFormatter.formatShort(pace.dailyRate), pal.warning)),
                  const SizedBox(width: 8),
                  Expanded(child: _miniStat('أيام متبقية', '${pace.remainingDays}', pal.primaryPink)),
                ],
              ),
              if (pace.stockupTotal > 0.005) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: pal.primaryBlue.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: pal.primaryBlue.withOpacity(0.35)),
                  ),
                  child: Text(
                    'استُثني من تمديد الوتيرة تخزين كبير بمجموع ${CurrencyFormatter.formatShort(pace.stockupTotal)} (يُحتسب مرة واحدة). '
                    'التوقع بعد الاستثناء ${CurrencyFormatter.formatShort(pace.projectedTotal)}، '
                    'وبدون استثناء ${CurrencyFormatter.formatShort(pace.rawProjectedTotal)}. '
                    'إن كنت ستكرر التخزين فاعتبر الرقم الأعلى أقرب للواقع.',
                    style: TextStyle(color: pal.textSecondary, fontSize: 12, height: 1.6),
                  ),
                ),
              ],
              if (pace.elapsedDays < 7) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: pal.warning.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: pal.warning.withOpacity(0.4)),
                  ),
                  child: Text(
                    'الفترة في بدايتها (اليوم ${pace.elapsedDays} من ${pace.totalDays})، فالتوقع تقريبي ويزداد دقة بعد أسبوع تقريباً.',
                    style: TextStyle(color: pal.textSecondary, fontSize: 12, height: 1.6),
                  ),
                ),
              ],
            ],
            const SizedBox(height: 28),
            Text(
              _sectionTitle(),
              style: TextStyle(color: pal.textPrimary, fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            if (_mode == 0) ..._capsOnlyList(categories.where((c) => c.hasCap).toList(), income)
            else if (_mode == 1) ..._detailList(result)
            else ..._paceList(pace),
            const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }

  // ---------- النصوص حسب السيناريو ----------

  String _heroTitle(bool surplus) {
    switch (_mode) {
      case 1:
        return surplus ? 'متاح بعد السقوف والفعلي' : 'عجز بعد السقوف والفعلي';
      case 2:
        return surplus ? 'فائض متوقع في نهاية الفترة' : 'عجز متوقع في نهاية الفترة';
      default:
        return surplus ? 'متاح بعد السقوف' : 'عجز بعد السقوف';
    }
  }

  String _totalLabel() {
    switch (_mode) {
      case 1:
        return 'المصروفات المحتسبة';
      case 2:
        return 'المصروفات المتوقعة';
      default:
        return 'إجمالي السقوف';
    }
  }

  String _sectionTitle() {
    switch (_mode) {
      case 1:
        return 'تفاصيل المصروفات المحتسبة';
      case 2:
        return 'التوقع لكل تصنيف';
      default:
        return 'توزيع السقوف من الدخل';
    }
  }

  // ---------- مفتاح التبديل ----------

  Widget _toggle() {
    Widget cell(int mode, String label) {
      final selected = _mode == mode;
      return Expanded(
        child: GestureDetector(
          onTap: () => setState(() => _mode = mode),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
            decoration: BoxDecoration(
              gradient: selected ? pal.primaryGradient : null,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  style: TextStyle(
                    color: selected ? Colors.white : pal.textSecondary,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: pal.card,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(children: [
        cell(0, 'السقوف فقط'),
        cell(1, 'السقوف + الفعلي'),
        cell(2, 'حسب وتيرتك'),
      ]),
    );
  }

  // ---------- السيناريو الأول: السقوف فقط ----------

  List<Widget> _capsOnlyList(List<ExpenseCategory> cappedCategories, double income) {
    if (cappedCategories.isEmpty) {
      return [
        Text('لا توجد تصنيفات لها سقوف مالية حالياً', style: TextStyle(color: pal.textSecondary)),
      ];
    }
    return cappedCategories.map<Widget>((cat) {
      final double percentOfIncome = income > 0 ? (cat.cap! / income) * 100 : 0;
      return Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: pal.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: pal.isLight ? pal.divider : Colors.white.withOpacity(0.05)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(cat.name, style: TextStyle(color: pal.textPrimary, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text('يمثل ${percentOfIncome.toStringAsFixed(1)}% من دخلك', style: TextStyle(color: pal.textMuted, fontSize: 11)),
                ],
              ),
            ),
            Text(CurrencyFormatter.formatShort(cat.cap!), style: TextStyle(color: pal.primaryPink, fontWeight: FontWeight.bold, fontSize: 16)),
          ],
        ),
      );
    }).toList();
  }

  // ---------- السيناريو الثاني: السقوف + الفعلي ----------

  List<Widget> _detailList(ScenarioResult result) {
    if (result.rows.isEmpty) {
      return [
        Text('لا توجد سقوف ولا مصروفات فعلية في هذه الفترة', style: TextStyle(color: pal.textSecondary)),
      ];
    }
    return [
      ...result.rows.map(_detailRow),
      const SizedBox(height: 8),
      Text(
        'يُحسب السقف كاملاً لكل تصنيف له سقف حتى لو لم تصل إليه، وإذا تجاوزته يُحسب المصروف الفعلي. وتُضاف المصروفات الفعلية للتصنيفات التي بلا سقف.',
        style: TextStyle(color: pal.textMuted, fontSize: 11, height: 1.6),
      ),
    ];
  }

  Widget _detailRow(ScenarioRow r) {
    final over = r.overCap;
    final subtitle = r.hasCap
        ? 'السقف ${CurrencyFormatter.formatShort(r.cap!)} · الفعلي ${CurrencyFormatter.formatShort(r.actual)}'
        : 'الفعلي ${CurrencyFormatter.formatShort(r.actual)}';

    return _rowCard(
      name: r.name,
      subtitle: subtitle,
      amount: r.counted,
      highlight: over,
      tags: [
        if (over) _tag('تجاوز السقف', pal.danger)
        else if (!r.hasCap) _tag('بلا سقف', pal.warning),
      ],
    );
  }

  // ---------- السيناريو الثالث: حسب وتيرتك ----------

  List<Widget> _paceList(PaceResult pace) {
    if (pace.rows.isEmpty) {
      return [
        Text('لا توجد مصروفات فعلية أو ثابتة بسقف في هذه الفترة', style: TextStyle(color: pal.textSecondary)),
      ];
    }
    return [
      ...pace.rows.map(_paceRow),
      const SizedBox(height: 8),
      Text(
        'التصنيفات «بوتيرة» تُمدَّد بمعدل صرفك اليومي حتى آخر الفترة، مع استثناء أيام التخزين الكبيرة (يوم يبلغ ضعف وسيط أيام الصرف في التصنيف، بعد 5 أيام صرف على الأقل) فتُحتسب مرة واحدة. «مرة واحدة» تُحتسب بفعليها فقط. «غير منتظم» يُحتسب بالأكبر بين فعليه ومتوسط الفترات السابقة. والثابتة بسقفها (أو بفعليها إن لم يكن لها سقف). والتوقع تقريبي. غيّر نوع الاحتساب من تعديل التصنيف في شاشة المصروفات.',
        style: TextStyle(color: pal.textMuted, fontSize: 11, height: 1.6),
      ),
    ];
  }

  Widget _paceRow(PaceRow r) {
    final over = r.projectedOverCap;
    String subtitle;
    if (r.isFixed) {
      subtitle = r.hasCap
          ? 'السقف ${CurrencyFormatter.formatShort(r.cap!)} · الفعلي ${CurrencyFormatter.formatShort(r.actual)}'
          : 'الفعلي ${CurrencyFormatter.formatShort(r.actual)}';
    } else if (r.isOther) {
      subtitle = 'الفعلي ${CurrencyFormatter.formatShort(r.actual)}';
    } else if (r.mode == 'once') {
      subtitle = 'الفعلي ${CurrencyFormatter.formatShort(r.actual)} · يُحتسب مرة واحدة بلا تمديد'
          '${r.hasCap ? " · السقف ${CurrencyFormatter.formatShort(r.cap!)}" : ""}';
    } else if (r.mode == 'irregular') {
      subtitle = r.noHistory
          ? 'الفعلي ${CurrencyFormatter.formatShort(r.actual)} · لا فترات سابقة كافية، يُحتسب الفعلي فقط'
          : 'الفعلي ${CurrencyFormatter.formatShort(r.actual)} · متوسط الفترات السابقة ${CurrencyFormatter.formatShort(r.history ?? 0)}';
      if (r.hasCap) subtitle += ' · السقف ${CurrencyFormatter.formatShort(r.cap!)}';
    } else {
      subtitle = 'الفعلي ${CurrencyFormatter.formatShort(r.actual)} · المتوقع ${CurrencyFormatter.formatShort(r.projected)}'
          '${r.stockup > 0.005 ? " · منها تخزين ${CurrencyFormatter.formatShort(r.stockup)}" : ""}'
          '${r.hasCap ? " · السقف ${CurrencyFormatter.formatShort(r.cap!)}" : ""}';
    }

    return _rowCard(
      name: r.name,
      subtitle: subtitle,
      amount: r.projected,
      highlight: over,
      tags: [
        if (r.isFixed) _tag('ثابت', pal.primaryBlue),
        if (r.mode == 'once') _tag('مرة واحدة', pal.warning),
        if (r.mode == 'irregular') _tag('غير منتظم', pal.warning),
        if (r.noHistory) _tag('بيانات غير كافية', pal.textMuted),
        if (r.stockup > 0.005) _tag('يتضمن تخزين', pal.primaryBlue),
        if (over) _tag(r.isFixed ? 'تجاوز السقف' : 'متوقع تجاوز', pal.danger),
      ],
    );
  }

  // ---------- مكونات مشتركة ----------

  Widget _rowCard({
    required String name,
    required String subtitle,
    required double amount,
    required bool highlight,
    required List<Widget> tags,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: pal.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: highlight ? pal.danger.withOpacity(0.4) : (pal.isLight ? pal.divider : Colors.white.withOpacity(0.05)),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        name,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: pal.textPrimary, fontWeight: FontWeight.bold),
                      ),
                    ),
                    for (final t in tags) ...[
                      const SizedBox(width: 6),
                      t,
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                Text(subtitle, style: TextStyle(color: pal.textMuted, fontSize: 11, height: 1.5)),
              ],
            ),
          ),
          Text(
            CurrencyFormatter.formatShort(amount),
            style: TextStyle(
              color: highlight ? pal.danger : pal.primaryPink,
              fontWeight: FontWeight.bold,
              fontSize: 16,
            ),
          ),
        ],
      ),
    );
  }

  Widget _tag(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withOpacity(0.15),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(text, style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w600)),
    );
  }

  Widget _miniStat(String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
      decoration: BoxDecoration(
        color: pal.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withOpacity(0.3)),
      ),
      child: Column(
        children: [
          Text(label, style: TextStyle(color: pal.textSecondary, fontSize: 11)),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(color: color, fontSize: 14, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }

  Widget _stat(String label, double value) {
    return Column(
      children: [
        Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12)),
        const SizedBox(height: 4),
        Text(CurrencyFormatter.formatShort(value), style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
      ],
    );
  }
}
