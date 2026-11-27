import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_colors.dart';
import '../../core/utils/date_helper.dart';
import '../../providers/app_state.dart';
import '../../services/notification_service.dart';
import '../shared/widgets/gradient_button.dart';

class RemindersScreen extends StatefulWidget {
  const RemindersScreen({super.key});
  @override
  State<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends State<RemindersScreen> {
  final NotificationService _svc = NotificationService.instance;

  void _snack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<bool> _ensurePermission() async {
    final ok = await _svc.requestPermission();
    if (!ok && mounted) {
      _snack('الإشعارات غير مسموحة. فعّلها من إعدادات التطبيق في الهاتف');
    }
    return ok;
  }

  Future<void> _togglePayday(bool value) async {
    final payDay = context.read<AppState>().payDay;
    if (value && !await _ensurePermission()) return;
    await _svc.setPaydayEnabled(value, payDay: payDay);
    if (mounted) setState(() {});
  }

  Future<void> _toggleBackup(bool value) async {
    final payDay = context.read<AppState>().payDay;
    if (value && !await _ensurePermission()) return;
    await _svc.setBackupEnabled(value, payDay: payDay);
    if (mounted) setState(() {});
  }

  Future<void> _add() async {
    final payDay = context.read<AppState>().payDay;
    final titleCtrl = TextEditingController();
    int day = 1;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          backgroundColor: AppColors.cardElevated,
          title: const Text('تذكير شهري جديد',
              style: TextStyle(color: AppColors.textPrimary)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: titleCtrl,
                decoration: const InputDecoration(
                    labelText: 'العنوان (مثال: فاتورة الكهرباء)'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                value: day,
                dropdownColor: AppColors.cardElevated,
                decoration:
                    const InputDecoration(labelText: 'يوم التذكير من كل شهر'),
                items: [
                  for (var d = 1; d <= 28; d++)
                    DropdownMenuItem<int>(value: d, child: Text('$d')),
                ],
                onChanged: (v) => setLocal(() => day = v ?? day),
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('إلغاء')),
            TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('إضافة')),
          ],
        ),
      ),
    );
    final title = titleCtrl.text.trim();
    if (ok != true || title.isEmpty) return;
    if (!await _ensurePermission()) return;
    await _svc.addCustom(title, day, payDay: payDay);
    if (mounted) setState(() {});
  }

  Future<void> _remove(ReminderItem item) async {
    final payDay = context.read<AppState>().payDay;
    await _svc.removeCustom(item.id, payDay: payDay);
    if (mounted) setState(() {});
  }

  Future<void> _test() async {
    if (!await _ensurePermission()) return;
    await _svc.showTest();
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final last = appState.lastBackupAt;
    final items = _svc.customReminders;

    return Scaffold(
      appBar: AppBar(title: const Text('التذكيرات')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _switchTile(
              icon: Icons.payments_outlined,
              title: 'تذكير يوم الراتب',
              subtitle: 'كل شهر يوم ${appState.payDay} الساعة 9 صباحاً',
              value: _svc.paydayEnabled,
              onChanged: _togglePayday,
            ),
            _switchTile(
              icon: Icons.backup_outlined,
              title: 'تذكير النسخ الاحتياطي',
              subtitle: last == null
                  ? 'تذكير بعد يوم لأنك لم تأخذ نسخة بعد'
                  : 'بعد 7 أيام من آخر نسخة (${DateHelper.formatArabic(last)})',
              value: _svc.backupEnabled,
              onChanged: _toggleBackup,
            ),
            const SizedBox(height: 12),
            const Text('تذكيرات الفواتير والأقساط',
                style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            if (items.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text('لا توجد تذكيرات بعد',
                    style: TextStyle(color: AppColors.textMuted, fontSize: 13)),
              ),
            for (final item in items) _reminderTile(item),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _add,
              icon: const Icon(Icons.add),
              label: const Text('إضافة تذكير شهري'),
            ),
            const SizedBox(height: 24),
            GradientButton(
              label: 'تجربة إشعار الآن',
              icon: Icons.notifications_active_outlined,
              onPressed: _test,
            ),
            const SizedBox(height: 12),
            const Text(
              'ملاحظة: على بعض الهواتف (مثل شاومي وأوبو وفيفو) قد تتأخر الإشعارات أو لا تصل. فعّل «التشغيل التلقائي» وأزل قيود البطارية عن التطبيق من إعدادات الهاتف.',
              style: TextStyle(
                  color: AppColors.textSecondary, fontSize: 12, height: 1.6),
            ),
          ],
        ),
      ),
    );
  }

  Widget _switchTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      decoration: BoxDecoration(
          color: AppColors.card, borderRadius: BorderRadius.circular(14)),
      child: SwitchListTile(
        contentPadding: EdgeInsets.zero,
        activeColor: AppColors.primaryBlue,
        secondary: Icon(icon, color: AppColors.primaryBlue, size: 22),
        title: Text(title,
            style: const TextStyle(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w600,
                fontSize: 14)),
        subtitle: Text(subtitle,
            style: const TextStyle(
                color: AppColors.textSecondary, fontSize: 12)),
        value: value,
        onChanged: onChanged,
      ),
    );
  }

  Widget _reminderTile(ReminderItem item) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
          color: AppColors.card, borderRadius: BorderRadius.circular(14)),
      child: ListTile(
        leading: const Icon(Icons.receipt_long_outlined,
            color: AppColors.primaryBlue, size: 22),
        title: Text(item.title,
            style: const TextStyle(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w600,
                fontSize: 14)),
        subtitle: Text('كل شهر يوم ${item.day} الساعة 9 صباحاً',
            style: const TextStyle(
                color: AppColors.textSecondary, fontSize: 12)),
        trailing: IconButton(
          icon: const Icon(Icons.delete_outline, color: AppColors.danger),
          onPressed: () => _remove(item),
        ),
      ),
    );
  }
}
