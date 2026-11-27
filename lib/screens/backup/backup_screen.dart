import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_colors.dart';
import '../../core/utils/date_helper.dart';
import '../../providers/app_state.dart';
import '../../providers/category_provider.dart';
import '../../providers/expense_provider.dart';
import '../../providers/income_provider.dart';
import '../../providers/profile_provider.dart';
import '../../services/export_import_service.dart';
import '../shared/widgets/gradient_button.dart';

class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key});
  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  final ExportImportService _svc = ExportImportService();
  bool _busy = false;
  String? _safetyPath;

  @override
  void initState() {
    super.initState();
    _loadSafety();
  }

  Future<void> _loadSafety() async {
    final path = await _svc.latestSafetyBackup();
    if (mounted) setState(() => _safetyPath = path);
  }

  void _snack(String msg, {bool ok = false}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: ok ? AppColors.success : null,
    ));
  }

  // ---------- تصدير ----------

  Future<void> _export() async {
    final appState = context.read<AppState>();
    setState(() => _busy = true);
    String? path;
    try {
      final name =
          'mizaniyati_backup_${DateHelper.toDbDate(DateTime.now())}.json';
      path = await _svc.backupFullDatabase(name);
    } catch (_) {
      path = null;
    }
    if (path != null) await appState.markBackupDone();
    if (!mounted) return;
    setState(() => _busy = false);
    if (path != null) _snack('تم حفظ النسخة الاحتياطية بنجاح ✅', ok: true);
  }

  // ---------- استيراد ----------

  Future<void> _import() async {
    final res = await FilePicker.platform
        .pickFiles(type: FileType.custom, allowedExtensions: ['json']);
    if (res == null || res.files.isEmpty) return;
    final path = res.files.first.path;
    if (path == null) return;

    final info = await _svc.inspectFullBackup(path);
    if (!mounted) return;
    if (info == null) {
      _snack(
          'هذا الملف ليس نسخة احتياطية شاملة. لاستيراد مصروفات استخدم «استيراد مصروفات» من القائمة');
      return;
    }
    if (await _confirmRestore(info, 'استعادة نسخة احتياطية') != true) return;
    await _restore(path);
  }

  Future<void> _undo() async {
    final path = _safetyPath;
    if (path == null) return;
    final info = await _svc.inspectFullBackup(path);
    if (!mounted) return;
    if (info == null) {
      _snack('تعذّر قراءة نسخة الأمان');
      return;
    }
    if (await _confirmRestore(info, 'التراجع عن آخر استعادة') != true) return;
    await _restore(path);
  }

  Future<bool?> _confirmRestore(FullBackupInfo info, String title) {
    final date = info.backupDate == null
        ? 'غير معروف'
        : DateHelper.formatArabic(info.backupDate!);
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.cardElevated,
        title: Text(title,
            style: const TextStyle(color: AppColors.textPrimary)),
        content: Text(
          'تاريخ النسخة: $date\n'
          'المصروفات: ${info.expenses}\n'
          'قيود الدخل: ${info.incomeEntries}\n'
          'مصادر الدخل: ${info.incomeSources}\n'
          'التصنيفات: ${info.categories}\n\n'
          'ستُستبدل بياناتك الحالية بالكامل. سيحفظ التطبيق نسخة أمان تلقائياً قبل الاستعادة، ويمكنك التراجع منها.',
          style: const TextStyle(color: AppColors.textSecondary, height: 1.6),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('استعادة')),
        ],
      ),
    );
  }

  Future<void> _restore(String path) async {
    setState(() => _busy = true);

    final safety = await _svc.createSafetyBackup();
    if (safety == null) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack('تعذّر إنشاء نسخة الأمان، لم تتم الاستعادة');
      return;
    }

    final ok = await _svc.restoreFullBackup(path);
    if (ok && mounted) {
      final appState = context.read<AppState>();
      await context.read<ProfileProvider>().load();
      await context.read<CategoryProvider>().load();
      await context.read<IncomeProvider>().load(appState.payDay);
      await context.read<ExpenseProvider>().load(appState.payDay);
    }
    if (!mounted) return;
    setState(() => _busy = false);
    await _loadSafety();
    if (!mounted) return;
    _snack(
      ok ? 'تمت استعادة النسخة الاحتياطية بنجاح ✅' : 'تعذّرت الاستعادة، لم تتغير بياناتك',
      ok: ok,
    );
  }

  // ---------- الواجهة ----------

  @override
  Widget build(BuildContext context) {
    final last = context.watch<AppState>().lastBackupAt;
    return Scaffold(
      appBar: AppBar(title: const Text('النسخ الاحتياطي')),
      body: _busy
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  _lastBackupBanner(last),
                  const SizedBox(height: 16),
                  _card(
                    icon: Icons.upload_outlined,
                    title: 'تصدير نسخة احتياطية',
                    subtitle:
                        'احفظ كل بياناتك في ملف واحد: المصروفات والدخل والتصنيفات والملف الشخصي. احتفظ به في Drive أو أرسله لنفسك.',
                    actionLabel: 'تصدير نسخة',
                    onPressed: _export,
                  ),
                  const SizedBox(height: 16),
                  _card(
                    icon: Icons.download_outlined,
                    title: 'استيراد نسخة احتياطية',
                    subtitle:
                        'استعد بياناتك من ملف نسخة احتياطية. تُستبدل البيانات الحالية، ويُحفظ قبلها نسخة أمان تلقائية.',
                    actionLabel: 'اختيار ملف النسخة',
                    onPressed: _import,
                  ),
                  if (_safetyPath != null) ...[
                    const SizedBox(height: 16),
                    OutlinedButton.icon(
                      onPressed: _undo,
                      icon: const Icon(Icons.undo),
                      label: const Text('التراجع عن آخر استعادة'),
                    ),
                  ],
                ],
              ),
            ),
    );
  }

  Widget _lastBackupBanner(DateTime? last) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(
            last == null ? Icons.warning_amber_rounded : Icons.check_circle_outline,
            color: last == null ? AppColors.warning : AppColors.success,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              last == null
                  ? 'لم تأخذ نسخة احتياطية بعد'
                  : 'آخر نسخة احتياطية: ${DateHelper.formatArabic(last)}',
              style: const TextStyle(
                  color: AppColors.textPrimary, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }

  Widget _card({
    required IconData icon,
    required String title,
    required String subtitle,
    required String actionLabel,
    required VoidCallback onPressed,
  }) =>
      Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.primaryBlue.withOpacity(0.15)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: AppColors.primaryBlue, size: 32),
            const SizedBox(height: 12),
            Text(title,
                style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(subtitle,
                style: const TextStyle(
                    color: AppColors.textSecondary, fontSize: 13, height: 1.5)),
            const SizedBox(height: 16),
            GradientButton(label: actionLabel, onPressed: onPressed),
          ],
        ),
      );
}
