import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_colors.dart';
import '../../core/utils/currency_formatter.dart';
import '../../providers/category_provider.dart';
import '../../providers/income_provider.dart';

class ScenariosScreen extends StatelessWidget {
  const ScenariosScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final income = context.watch<IncomeProvider>().periodTotal;
    final categories = context.watch<CategoryProvider>().categories;

    double totalCaps = 0;
    final cappedCategories = categories.where((c) => c.hasCap).toList();
    for (var cat in cappedCategories) {
      totalCaps += cat.cap!;
    }

    final difference = income - totalCaps;
    final isSurplus = difference >= 0;

    return Scaffold(
      appBar: AppBar(title: const Text('السيناريوهات')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: isSurplus
                      ? [AppColors.success.withOpacity(0.8), AppColors.primaryBlue]
                      : [AppColors.danger.withOpacity(0.8), AppColors.primaryPink],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(24),
                boxShadow: [
                  BoxShadow(
                    color: (isSurplus ? AppColors.success : AppColors.danger).withOpacity(0.3),
                    blurRadius: 20,
                    offset: const Offset(0, 10),
                  )
                ],
              ),
              child: Column(
                children: [
                  Text(
                    isSurplus ? 'فائض متوقع' : 'عجز متوقع',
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
                      _stat('إجمالي السقوف', totalCaps),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 32),
            const Text('توزيع السقوف من الدخل', style: TextStyle(color: AppColors.textPrimary, fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            if (cappedCategories.isEmpty)
              const Text('لا توجد تصنيفات لها سقوف مالية حالياً', style: TextStyle(color: AppColors.textSecondary))
            else
              ...cappedCategories.map((cat) {
                final percentOfIncome = income > 0 ? (cat.cap! / income) * 100 : 0;
                return Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.card,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.white.withOpacity(0.05)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(cat.name, style: const TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold)),
                            const SizedBox(height: 4),
                            Text('يمثل ${percentOfIncome.toStringAsFixed(1)}% من دخلك', style: const TextStyle(color: AppColors.textMuted, fontSize: 11)),
                          ],
                        ),
                      ),
                      Text(CurrencyFormatter.formatShort(cat.cap!), style: const TextStyle(color: AppColors.primaryPink, fontWeight: FontWeight.bold, fontSize: 16)),
                    ],
                  ),
                );
              }),
            const SizedBox(height: 40),
          ],
        ),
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
