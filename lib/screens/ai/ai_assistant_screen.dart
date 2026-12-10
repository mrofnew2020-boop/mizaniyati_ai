import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_palette.dart';
import '../../core/utils/date_helper.dart';
import '../../providers/app_state.dart';
import '../../providers/category_provider.dart';
import '../../providers/expense_provider.dart';
import '../../providers/income_provider.dart';
import '../../services/ai_bridge_service.dart';
import '../../services/expense_service.dart';
import '../shared/widgets/gradient_button.dart';

class AiAssistantScreen extends StatefulWidget {
  const AiAssistantScreen({super.key});
  @override
  State<AiAssistantScreen> createState() => _AiAssistantScreenState();
}

class _AiAssistantScreenState extends State<AiAssistantScreen> {
  // لوحة الألوان الحالية حسب المظهر المختار
  AppPalette get pal => context.palette;
  final _svc = AiBridgeService();
  final _notesCtrl = TextEditingController();
  final Set<String> _excluded = {};
  bool _building = false;

  @override
  void dispose() {
    _notesCtrl.dispose();
    super.dispose();
  }

  /// إجمالي كل تصنيف في الفترة الحالية (بالاسم).
  Map<String, double> _catTotals(
      ExpenseProvider expense, CategoryProvider categories) {
    final out = <String, double>{};
    for (final e in expense.categoryTotals.entries) {
      final c = categories.byId(e.key);
      if (c == null) continue;
      out[c.name] = e.value;
    }
    return out;
  }

  /// يبني نص التقرير من بيانات الفترة الحالية.
  Future<String> _report() async {
    final income = context.read<IncomeProvider>().periodTotal;
    final expense = context.read<ExpenseProvider>();
    final categories = context.read<CategoryProvider>();
    final payDay = context.read<AppState>().payDay;

    final (start, end) = DateHelper.currentPeriod(payDay);
    final catTotals = _catTotals(expense, categories);
    final caps = <String, double>{};
    for (final e in expense.categoryTotals.entries) {
      final c = categories.byId(e.key);
      if (c == null) continue;
      if (c.hasCap) caps[c.name] = c.cap!;
    }

    // نجلب كل عمليات الفترة (بحد مرتفع) لتحليل سلوك الصرف اليومي
    final rows =
        await ExpenseService().getExpensesBetween(start, end, limit: 5000);
    final items = <ReportExpense>[
      for (final e in rows)
        ReportExpense(
          category: categories.byId(e.categoryId)?.name ??
              e.categoryNameSnapshot,
          date: DateHelper.fromDbDate(e.date),
          amount: e.amount,
          note: e.note,
          member: e.memberName,
        ),
    ];

    return _svc.buildReport(
      totalIncome: income,
      totalExpense: expense.periodTotal,
      categoryTotals: catTotals,
      capsByCategory: caps,
      periodStart: start,
      periodEnd: end,
      payDay: payDay,
      expenses: items,
      excludedCategories: Set<String>.from(_excluded),
      userNotes: _notesCtrl.text,
      today: DateTime.now(),
    );
  }

  void _snack(String msg, {Color? color}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(backgroundColor: color, content: Text(msg)));
  }

  /// مشاركة التقرير مباشرة مع تطبيق AI عبر قائمة المشاركة.
  Future<void> _shareReport() async {
    setState(() => _building = true);
    try {
      final text = await _report();
      await _svc.shareReport(text);
    } catch (_) {
      if (mounted) _snack('تعذّرت المشاركة، جرّب زر النسخ ثم الصق التقرير يدوياً');
    } finally {
      if (mounted) setState(() => _building = false);
    }
  }

  /// نسخ التقرير للحافظة (خيار احتياطي).
  Future<void> _copyReport() async {
    setState(() => _building = true);
    try {
      final text = await _report();
      await _svc.copyReportToClipboard(text);
      if (mounted) {
        _snack('تم نسخ التقرير ✓ — الصقه في أي تطبيق AI', color: pal.success);
      }
    } catch (_) {
      if (mounted) _snack('تعذّر إنشاء التقرير');
    } finally {
      if (mounted) setState(() => _building = false);
    }
  }

  /// معاينة النص قبل إرساله لأي تطبيق.
  Future<void> _preview() async {
    setState(() => _building = true);
    String text;
    try {
      text = await _report();
    } catch (_) {
      if (mounted) {
        setState(() => _building = false);
        _snack('تعذّر إنشاء التقرير');
      }
      return;
    }
    if (!mounted) return;
    setState(() => _building = false);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: pal.cardElevated,
        title: Text('معاينة التقرير',
          style: TextStyle(color: pal.textPrimary, fontSize: 16)),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: SelectableText(text,
              style: TextStyle(color: pal.textSecondary,
                fontSize: 12, height: 1.6)),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إغلاق')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final expense = context.watch<ExpenseProvider>();
    final categories = context.watch<CategoryProvider>();
    final totals = _catTotals(expense, categories);
    final names = totals.keys.toList()
      ..sort((a, b) => totals[b]!.compareTo(totals[a]!));

    return Scaffold(
      appBar: AppBar(title: const Text('المستشار الذكي')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(gradient: pal.primaryGradient,
                borderRadius: BorderRadius.circular(20)),
              child: Row(
                children: [
                  const Icon(Icons.psychology, color: Colors.white, size: 40),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: const [
                        Text('مستشارك المالي بالذكاء الاصطناعي',
                          style: TextStyle(color: Colors.white,
                            fontSize: 16, fontWeight: FontWeight.w700)),
                        SizedBox(height: 4),
                        Text('يحلل بياناتك وسلوك صرفك ويقترح سيناريوهات توفير واقعية',
                          style: TextStyle(color: Colors.white70, fontSize: 12)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            Text('الخطوة 1: جهّز التقرير',
              style: TextStyle(color: pal.textPrimary,
                fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: pal.card,
                borderRadius: BorderRadius.circular(16)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('استبعاد من حساب المعدل اليومي',
                    style: TextStyle(color: pal.textPrimary,
                      fontSize: 14, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Text(
                    'اختر البنود الثابتة أو الاستثنائية التي دُفعت مرة واحدة '
                    '(مثل التعليم أو الديون أو الأقساط). تُعتبر مدفوعة بالكامل '
                    'ولا تدخل في حساب المعدل والتوقع.',
                    style: TextStyle(color: pal.textSecondary,
                      fontSize: 12, height: 1.5)),
                  const SizedBox(height: 10),
                  if (names.isEmpty)
                    Text('لا توجد مصروفات في الفترة الحالية بعد',
                      style: TextStyle(color: pal.textMuted, fontSize: 12))
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        for (final n in names)
                          FilterChip(
                            label: Text('$n (${totals[n]!.toStringAsFixed(0)})'),
                            selected: _excluded.contains(n),
                            visualDensity: VisualDensity.compact,
                            onSelected: (v) => setState(() {
                              if (v) {
                                _excluded.add(n);
                              } else {
                                _excluded.remove(n);
                              }
                            }),
                          ),
                      ],
                    ),
                  const SizedBox(height: 16),
                  Text('ملاحظات إضافية (اختياري)',
                    style: TextStyle(color: pal.textPrimary,
                      fontSize: 14, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _notesCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      hintText: 'مثال: التعليم دفعة غير شهرية، واشتريت بقالة '
                          'بالجملة يوم 26'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            Text('الخطوة 2: شارك التقرير',
              style: TextStyle(color: pal.textPrimary,
                fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: pal.card,
                borderRadius: BorderRadius.circular(16)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'سيتم إنشاء ملخص مالي للفترة الحالية يشمل تحليل سلوك '
                    'الصرف اليومي. لن يُرسل أي شيء إلا بعد أن تختار أنت '
                    'التطبيق من قائمة المشاركة.',
                    style: TextStyle(color: pal.textSecondary,
                      fontSize: 13, height: 1.5)),
                  const SizedBox(height: 14),
                  GradientButton(
                    label: 'مشاركة التقرير مع تطبيق AI',
                    icon: Icons.share, loading: _building,
                    onPressed: _shareReport),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _building ? null : _copyReport,
                          icon: const Icon(Icons.copy, size: 18),
                          label: const Text('نسخ فقط'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _building ? null : _preview,
                          icon: const Icon(Icons.visibility_outlined, size: 18),
                          label: const Text('معاينة'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            Text('الخطوة 3: اختر التطبيق',
              style: TextStyle(color: pal.textPrimary,
                fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: pal.card,
                borderRadius: BorderRadius.circular(16)),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.chat_bubble_outline,
                    color: pal.primaryPink, size: 22),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'ستظهر قائمة المشاركة: اختر منها ChatGPT أو Gemini أو '
                      'Claude أو Copilot أو DeepSeek أو Perplexity (ما دام '
                      'مثبتاً على جوالك). سيفتح التطبيق والتقرير جاهز في خانة '
                      'الكتابة، فاضغط إرسال.\n\n'
                      'إن لم يظهر التطبيق في القائمة، استخدم «نسخ فقط» '
                      'ثم افتح التطبيق والصق.',
                      style: TextStyle(color: pal.textSecondary,
                        fontSize: 13, height: 1.6)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }
}
