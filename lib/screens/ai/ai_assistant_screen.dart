import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_palette.dart';
import '../../core/utils/date_helper.dart';
import '../../providers/app_state.dart';
import '../../providers/category_provider.dart';
import '../../providers/expense_provider.dart';
import '../../providers/income_provider.dart';
import '../../services/ai_bridge_service.dart';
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
  bool _building = false;

  /// يبني نص التقرير من بيانات الفترة الحالية.
  String _report() {
    final income = context.read<IncomeProvider>().periodTotal;
    final expense = context.read<ExpenseProvider>();
    final categories = context.read<CategoryProvider>();
    final payDay = context.read<AppState>().payDay;

    final (start, end) = DateHelper.currentPeriod(payDay);
    final catTotals = <String, double>{};
    final caps = <String, double>{};
    for (final e in expense.categoryTotals.entries) {
      final c = categories.byId(e.key);
      if (c == null) continue;
      catTotals[c.name] = e.value;
      if (c.hasCap) caps[c.name] = c.cap!;
    }

    return _svc.buildReport(
      totalIncome: income, totalExpense: expense.periodTotal,
      categoryTotals: catTotals, capsByCategory: caps,
      periodStart: start, periodEnd: end, payDay: payDay);
  }

  void _snack(String msg, {Color? color}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(backgroundColor: color, content: Text(msg)));
  }

  /// مشاركة التقرير مباشرة مع تطبيق AI عبر قائمة المشاركة.
  Future<void> _shareReport() async {
    setState(() => _building = true);
    try {
      await _svc.shareReport(_report());
    } catch (_) {
      if (mounted) _snack('تعذّرت المشاركة، جرّب زر النسخ ثم الصق التقرير يدوياً');
    } finally {
      if (mounted) setState(() => _building = false);
    }
  }

  /// نسخ التقرير للحافظة (خيار احتياطي).
  Future<void> _copyReport() async {
    await _svc.copyReportToClipboard(_report());
    if (mounted) {
      _snack('تم نسخ التقرير ✓ — الصقه في أي تطبيق AI', color: pal.success);
    }
  }

  @override
  Widget build(BuildContext context) {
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
                        Text('يحلل بياناتك ويقترح سيناريوهات توفير واقعية',
                          style: TextStyle(color: Colors.white70, fontSize: 12)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            Text('الخطوة 1: شارك التقرير',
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
                    'سيتم إنشاء ملخص مالي للفترة الحالية. لن يُرسل أي شيء '
                    'إلا بعد أن تختار أنت التطبيق من قائمة المشاركة.',
                    style: TextStyle(color: pal.textSecondary,
                      fontSize: 13, height: 1.5)),
                  const SizedBox(height: 14),
                  GradientButton(
                    label: 'مشاركة التقرير مع تطبيق AI',
                    icon: Icons.share, loading: _building,
                    onPressed: _shareReport),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _building ? null : _copyReport,
                      icon: const Icon(Icons.copy, size: 18),
                      label: const Text('نسخ التقرير فقط'),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            Text('الخطوة 2: اختر التطبيق',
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
                      'إن لم يظهر التطبيق في القائمة، استخدم «نسخ التقرير فقط» '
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
