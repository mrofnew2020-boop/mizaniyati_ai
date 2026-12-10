import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/constants/app_constants.dart';

/// عملية صرف مبسّطة تُستخدم في تحليل سلوك الصرف داخل التقرير.
class ReportExpense {
  final String category;
  final DateTime date; // التاريخ فقط
  final double amount;
  final String? note;
  final String? member;

  const ReportExpense({
    required this.category,
    required this.date,
    required this.amount,
    this.note,
    this.member,
  });
}

class AiBridgeService {
  Future<List<AiAppInfo>> detectInstalledApps() async {
    // نعرض القائمة المعروفة دائماً (أندرويد يمنع قراءة قائمة الحزم)
    final results = <AiAppInfo>[];
    for (final app in AppConstants.knownAiApps) {
      results.add(AiAppInfo(name: app['name']!, package: app['package']!));
    }
    return results;
  }

  Future<bool> openApp(String package) async {
    try {
      final uri = Uri.parse('https://play.google.com/store/apps/details?id=$package');
      return launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }

  Future<void> copyReportToClipboard(String report) async {
    await Clipboard.setData(ClipboardData(text: report));
  }

  /// يفتح قائمة المشاركة ليختار المستخدم تطبيق الذكاء الاصطناعي
  /// فيصله التقرير مباشرة دون نسخ ولصق.
  Future<void> shareReport(String report) async {
    await Share.share(report, subject: 'تقرير ميزانيتي AI');
  }

  // ===== أدوات مساعدة للتقرير =====

  static DateTime _day(DateTime d) => DateTime.utc(d.year, d.month, d.day);

  static String _m(double v) => v.toStringAsFixed(0);

  static String _dm(DateTime d) => '${d.day}/${d.month}';

  static String _dmy(DateTime d) => '${d.day}/${d.month}/${d.year}';

  static String _pct(double part, double total) =>
      total > 0 ? (part / total * 100).toStringAsFixed(0) : '0';

  static const _weekdayNames = {
    1: 'الإثنين',
    2: 'الثلاثاء',
    3: 'الأربعاء',
    4: 'الخميس',
    5: 'الجمعة',
    6: 'السبت',
    7: 'الأحد',
  };

  // ترتيب الأسبوع في مصر: من السبت إلى الجمعة
  static const _weekOrder = [6, 7, 1, 2, 3, 4, 5];

  static double _sum(List<ReportExpense> list) =>
      list.fold(0.0, (s, e) => s + e.amount);

  static double _median(List<double> v) {
    final s = [...v]..sort();
    final m = s.length ~/ 2;
    return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
  }

  static Map<DateTime, double> _dayTotals(List<ReportExpense> list) {
    final out = <DateTime, double>{};
    for (final e in list) {
      final d = _day(e.date);
      out[d] = (out[d] ?? 0) + e.amount;
    }
    return out;
  }

  static String _short(String s, int max) =>
      s.length <= max ? s : '${s.substring(0, max)}…';

  /// تفاصيل يوم معيّن في تصنيف: الملاحظات وأصحاب العمليات.
  static String _dayDetail(List<ReportExpense> list, DateTime day) {
    final notes = <String>[];
    final members = <String>[];
    for (final e in list) {
      if (_day(e.date) != day) continue;
      final n = (e.note ?? '').trim();
      if (n.isNotEmpty && !notes.contains(n) && notes.length < 3) {
        notes.add(_short(n, 25));
      }
      final mem = (e.member ?? '').trim();
      if (mem.isNotEmpty && !members.contains(mem)) members.add(mem);
    }
    final b = StringBuffer();
    if (notes.isNotEmpty) b.write(' — ملاحظات: ${notes.join('، ')}');
    if (members.isNotEmpty) b.write(' — بواسطة: ${members.join('، ')}');
    return b.toString();
  }

  void _writeBehavior(
    StringBuffer buf,
    List<ReportExpense> items,
    int elapsed,
    DateTime now,
  ) {
    final itemsTotal = _sum(items);
    if (items.isEmpty || itemsTotal <= 0) return;

    final byCat = <String, List<ReportExpense>>{};
    for (final e in items) {
      byCat.putIfAbsent(e.category, () => []).add(e);
    }
    final cats = byCat.entries.toList()
      ..sort((a, b) => _sum(b.value).compareTo(_sum(a.value)));

    final allDays = _dayTotals(items);

    buf.writeln('');
    buf.writeln('--- سلوك الصرف (محسوب من عملياتي المسجلة، دون البنود المستبعدة) ---');
    buf.writeln(
        'عدد العمليات: ${items.length} في ${allDays.length} يوم صرف من أصل $elapsed يوماً مضت');

    // وتيرة آخر 7 أيام مقابل ما قبلها
    if (elapsed >= 10) {
      final last7Start = now.subtract(const Duration(days: 6));
      var last7 = 0.0;
      var before = 0.0;
      for (final e in items) {
        if (_day(e.date).isBefore(last7Start)) {
          before += e.amount;
        } else {
          last7 += e.amount;
        }
      }
      final beforeDays = elapsed - 7;
      buf.writeln(
          'متوسط الصرف اليومي: آخر 7 أيام ${_m(last7 / 7)} ج.م مقابل '
          '${_m(before / beforeDays)} ج.م للأيام التي قبلها');
    }

    // القفزات لكل تصنيف
    buf.writeln('');
    buf.writeln(
        'القفزات (يوم صرف لا يقل عن ضعف وسيط أيام الصرف في نفس التصنيف):');
    var anySpike = false;
    for (final c in cats) {
      final total = _sum(c.value);
      if (total < itemsTotal * 0.03) continue;
      final days = _dayTotals(c.value);
      if (days.length < 4) continue;
      final med = _median(days.values.toList());
      final spikes = days.entries
          .where((d) => d.value >= med * 2 && d.value >= total * 0.05)
          .toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      if (spikes.isEmpty) continue;
      anySpike = true;
      final spikeSum = spikes.fold(0.0, (s, d) => s + d.value);
      buf.writeln(
          '- ${c.key}: ${spikes.length} قفزة بمجموع ${_m(spikeSum)} ج.م '
          '(${_pct(spikeSum, total)}% من التصنيف)، وسيط يوم الصرف ${_m(med)} ج.م');
      for (final s in spikes.take(5)) {
        buf.writeln(
            '    • ${_dm(s.key)} (${_weekdayNames[s.key.weekday]}): '
            '${_m(s.value)} ج.م${_dayDetail(c.value, s.key)}');
      }
    }
    if (!anySpike) {
      buf.writeln('- لم تُرصد قفزات واضحة في التصنيفات المتاحة');
    }

    // أكبر أيام الإنفاق
    final topDays = allDays.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    buf.writeln('');
    buf.writeln('أكبر 5 أيام إنفاق:');
    for (final d in topDays.take(5)) {
      // أكبر تصنيف في هذا اليوم
      final perCat = <String, double>{};
      for (final e in items) {
        if (_day(e.date) == d.key) {
          perCat[e.category] = (perCat[e.category] ?? 0) + e.amount;
        }
      }
      final top = perCat.entries.reduce((a, b) => a.value >= b.value ? a : b);
      buf.writeln(
          '- ${_dm(d.key)} (${_weekdayNames[d.key.weekday]}): ${_m(d.value)} ج.م '
          '(${_pct(d.value, itemsTotal)}% من الإجمالي، أكبرها: ${top.key})');
    }

    // التسلسل اليومي لأعلى التصنيفات
    buf.writeln('');
    buf.writeln('التسلسل اليومي لأعلى التصنيفات (يوم/شهر: مبلغ):');
    var shown = 0;
    for (final c in cats) {
      if (shown >= 5) break;
      if (c.value.length < 3) continue;
      shown++;
      final days = _dayTotals(c.value);
      final keys = days.keys.toList()..sort();
      final avg = _sum(c.value) / c.value.length;
      buf.writeln(
          '- ${c.key} (${c.value.length} عملية، متوسط العملية ${_m(avg)} ج.م): '
          '${keys.map((k) => '${_dm(k)}: ${_m(days[k]!)}').join('، ')}');
    }

    // أيام الأسبوع
    if (elapsed >= 14) {
      final perWd = <int, double>{};
      for (final e in items) {
        final w = _day(e.date).weekday;
        perWd[w] = (perWd[w] ?? 0) + e.amount;
      }
      buf.writeln('');
      buf.writeln('توزيع الصرف على أيام الأسبوع (عيّنة صغيرة، لا تبالغ في استنتاجها):');
      buf.writeln(_weekOrder
          .map((w) => '${_weekdayNames[w]}: ${_m(perWd[w] ?? 0)}')
          .join('، '));
    }
  }

  String buildReport({
    required double totalIncome,
    required double totalExpense,
    required Map<String, double> categoryTotals,
    required Map<String, double> capsByCategory,
    required DateTime periodStart,
    required DateTime periodEnd,
    required int payDay,
    List<ReportExpense> expenses = const [],
    Set<String> excludedCategories = const {},
    String? userNotes,
    DateTime? today,
  }) {
    final now = _day(today ?? DateTime.now());
    final start = _day(periodStart);
    final end = _day(periodEnd);
    final totalDays = end.difference(start).inDays + 1;
    var elapsed = now.difference(start).inDays + 1;
    if (elapsed < 1) elapsed = 1;
    if (elapsed > totalDays) elapsed = totalDays;
    final remaining = totalDays - elapsed;

    var excludedSum = 0.0;
    for (final n in excludedCategories) {
      excludedSum += categoryTotals[n] ?? 0;
    }
    var included = totalExpense - excludedSum;
    if (included < 0) included = 0;
    final rate = included / elapsed;
    final net = totalIncome - totalExpense;
    final ratio = totalIncome > 0 ? (totalExpense / totalIncome * 100) : 0.0;
    final projectedTotal = excludedSum + rate * totalDays;
    final projectedBalance = totalIncome - projectedTotal;

    final buf = StringBuffer();
    buf.writeln('أنت خبير في التخطيط المالي الشخصي وتحليل سلوك الإنفاق. حلل البيانات التالية بالعربية وأعطني:');
    buf.writeln('1) تشخيصاً سريعاً للوضع المالي مع توقع نهاية الفترة (هل أتجه لعجز؟ وكم؟)');
    buf.writeln('2) تحليل سلوك الصرف: ميّز بين التخزين المخطط والصرف الاندفاعي، وحدد القفزات والأنماط المتكررة (أيام الأسبوع، بداية الفترة...) في أي تصنيف');
    buf.writeln('3) أكبر 3 بؤر إنفاق يجب معالجتها');
    buf.writeln('4) حداً يومياً مقترحاً للتصنيفات العشوائية مع علامات تنبيه واضحة تنبهني متى أتجاوزها');
    buf.writeln('5) سيناريوهين واقعيين للتوفير');
    buf.writeln('6) توصيات عملية قابلة للتنفيذ');
    buf.writeln('نبّهني صراحةً لأي سلوك مشابه في تصنيفات أخرى، وإن كانت العيّنة صغيرة فقل ذلك ولا تبالغ في الاستنتاج.');
    buf.writeln('');
    buf.writeln('--- بياناتي ---');
    buf.writeln('العملة: جنيه مصري (ج.م)');
    buf.writeln('يوم الراتب: $payDay');
    buf.writeln('الفترة: من ${_dmy(start)} إلى ${_dmy(end)} ($totalDays يوماً)');
    buf.writeln('مضى $elapsed يوماً (شاملاً اليوم) والمتبقي $remaining يوماً، وتاريخ اليوم ${_dmy(now)}');
    buf.writeln('إجمالي الدخل: ${_m(totalIncome)} ج.م');
    buf.writeln('إجمالي المصروفات حتى الآن: ${_m(totalExpense)} ج.م');
    buf.writeln('المتبقي من الدخل حتى الآن: ${_m(net)} ج.م');
    buf.writeln('نسبة الإنفاق: ${ratio.toStringAsFixed(1)}%');
    buf.writeln('');
    buf.writeln('--- الإيقاع والتوقع ---');
    if (excludedCategories.isNotEmpty) {
      buf.writeln(
          'بنود مستبعدة من حساب المعدل اليومي (تُعتبر مدفوعة بالكامل ولا تتكرر في بقية الفترة): '
          '${excludedCategories.join('، ')} — مجموعها ${_m(excludedSum)} ج.م');
    }
    buf.writeln(
        'المصروفات المحتسبة في المعدل: ${_m(included)} ج.م، '
        'بمعدل ${_m(rate)} ج.م يومياً');
    if (remaining > 0) {
      buf.writeln(
          net > 0
              ? 'المتاح يومياً لبقية الفترة: ${_m(net / remaining)} ج.م'
              : 'المتاح لبقية الفترة: صفر أو أقل (المتبقي من الدخل ${_m(net)} ج.م)');
    }
    if (rate > 0 && net > 0) {
      buf.writeln(
          'يكفي المتبقي من الدخل نحو ${(net / rate).floor()} يوماً بنفس المعدل '
          '(المتبقي من الفترة $remaining يوماً)');
    }
    buf.writeln(
        'المتوقع في نهاية الفترة إن استمر نفس المعدل: مصروفات ${_m(projectedTotal)} ج.م، '
        'والنتيجة ${projectedBalance >= 0 ? 'فائض' : 'عجز'} ${_m(projectedBalance.abs())} ج.م');
    buf.writeln('');
    buf.writeln('تفصيل الإنفاق حسب التصنيف:');
    final sorted = categoryTotals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    for (final e in sorted) {
      final cap = capsByCategory[e.key];
      final capStr =
          cap != null && cap > 0 ? ' (السقف: ${_m(cap)})' : '';
      final exStr =
          excludedCategories.contains(e.key) ? ' [مستبعد من المعدل]' : '';
      buf.writeln('- ${e.key}: ${_m(e.value)} ج.م$capStr$exStr');
    }

    final items = expenses
        .where((e) => !excludedCategories.contains(e.category))
        .toList();
    _writeBehavior(buf, items, elapsed, now);

    final notes = (userNotes ?? '').trim();
    if (notes.isNotEmpty) {
      buf.writeln('');
      buf.writeln('--- ملاحظات مني ---');
      buf.writeln(_short(notes, 600));
    }

    buf.writeln('');
    buf.writeln('ركّز على نصائح واقعية للاقتصاد المصري.');
    return buf.toString();
  }
}

class AiAppInfo {
  final String name;
  final String package;
  const AiAppInfo({required this.name, required this.package});
}
