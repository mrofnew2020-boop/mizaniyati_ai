import 'dart:io';
import 'package:image_picker/image_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_palette.dart';
import '../../models/user_profile.dart';
import '../../providers/app_state.dart';
import '../../providers/profile_provider.dart';
import '../../services/app_lock_service.dart';
import '../shared/widgets/gradient_button.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});
  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  String? _imagePath;
  bool _loaded = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final p = await context.read<ProfileProvider>().getProfile();
    if (p != null) {
      _nameCtrl.text = p.name;
      _phoneCtrl.text = p.phone ?? '';
      _emailCtrl.text = p.email ?? '';
      _imagePath = p.imagePath;
    }
    if (mounted) setState(() => _loaded = true);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _emailCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    final picker = ImagePicker();
    final x = await picker.pickImage(source: ImageSource.gallery, imageQuality: 70);
    if (x == null) return;
    final provider = context.read<ProfileProvider>();
    final saved = await provider.persistImage(x.path);
    if (mounted) setState(() => _imagePath = saved);
  }

  Future<void> _save() async {
    final p = context.palette;
    setState(() => _saving = true);
    final appState = context.read<AppState>();
    final role = appState.role ?? 'manager';
    final profile = UserProfile(
      name: _nameCtrl.text.trim(),
      phone: _phoneCtrl.text.trim().isEmpty ? null : _phoneCtrl.text.trim(),
      email: _emailCtrl.text.trim().isEmpty ? null : _emailCtrl.text.trim(),
      imagePath: _imagePath, role: role);
    await context.read<ProfileProvider>().save(profile);
    await appState.setUserName(profile.name);
    if (mounted) {
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        backgroundColor: p.success, content: Text('تم الحفظ ✓')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    if (!_loaded) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return Scaffold(
      appBar: AppBar(title: const Text('الملف الشخصي')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Center(
              child: GestureDetector(
                onTap: _pickImage,
                child: Stack(
                  alignment: Alignment.bottomRight,
                  children: [
                    CircleAvatar(
                      radius: 52,
                      backgroundColor: p.cardElevated,
                      backgroundImage: _imagePath != null ? FileImage(File(_imagePath!)) : null,
                      child: _imagePath == null
                        ? Icon(Icons.person, size: 50, color: p.textMuted)
                        : null),
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: p.primaryBlue, shape: BoxShape.circle),
                      child: const Icon(Icons.camera_alt, color: Colors.white, size: 16)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),
            TextField(controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: 'الاسم', prefixIcon: Icon(Icons.person_outline))),
            const SizedBox(height: 12),
            TextField(controller: _phoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'الهاتف', prefixIcon: Icon(Icons.phone_outlined))),
            const SizedBox(height: 12),
            TextField(controller: _emailCtrl,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                labelText: 'البريد', prefixIcon: Icon(Icons.email_outlined))),
            const SizedBox(height: 24),
            GradientButton(label: 'حفظ التغييرات',
              icon: Icons.check, loading: _saving, onPressed: _save),
            const SizedBox(height: 32),
            _themeTile(),
            _budgetModeTile(),
            _lockTile(),
            _info(icon: Icons.security, title: 'الخصوصية',
              subtitle: 'كل بياناتك محفوظة محلياً على هذا الجهاز فقط'),
            _info(icon: Icons.account_circle_outlined, title: 'الدور الحالي',
              subtitle: context.watch<AppState>().isManager
                ? 'مدير الميزانية' : 'مسجّل مصروفات'),
          ],
        ),
      ),
    );
  }

  Future<void> _toggleLock(bool enable) async {
    final p = context.palette;
    final appState = context.read<AppState>();
    final messenger = ScaffoldMessenger.of(context);
    final lock = AppLockService();

    if (enable && !await lock.isDeviceSupported()) {
      messenger.showSnackBar(SnackBar(
        backgroundColor: p.warning,
        content: Text('فعّل بصمة أو قفل شاشة للجهاز من إعدادات الهاتف أولاً')));
      return;
    }

    final ok = await lock.authenticate(
      reason: enable
          ? 'أكّد هويتك لتفعيل قفل التطبيق'
          : 'أكّد هويتك لإيقاف قفل التطبيق');
    if (!ok) return;
    await appState.setLockEnabled(enable);
  }

  Widget _budgetModeTile() {
    final p = context.palette;
    final appState = context.watch<AppState>();
    final untilEnd = appState.budgetUntilPeriodEnd;
    Widget option(String label, String hint, bool selected, VoidCallback onTap) {
      return GestureDetector(
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: p.background,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? p.primaryBlue : p.divider,
              width: selected ? 2 : 1,
            ),
          ),
          child: Row(
            children: [
              Icon(selected ? Icons.check_circle : Icons.circle_outlined,
                size: 18, color: selected ? p.primaryBlue : p.textMuted),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label,
                      style: TextStyle(color: p.textPrimary,
                        fontSize: 13, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text(hint,
                      style: TextStyle(color: p.textMuted, fontSize: 11)),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: p.card,
        borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.event_available_outlined, color: p.primaryBlue, size: 22),
              const SizedBox(width: 12),
              Text('حساب الأيام المتبقية للميزانية اليومية',
                style: TextStyle(color: p.textPrimary,
                  fontWeight: FontWeight.w600, fontSize: 14)),
            ],
          ),
          option('حتى نهاية الفترة الحالية',
            'من اليوم حتى آخر يوم في فترة الراتب الحالية',
            untilEnd, () => appState.setBudgetUntilPeriodEnd(true)),
          option('الطريقة السابقة',
            '30 يوماً من تاريخ أول دخل ثابت سُجّل',
            !untilEnd, () => appState.setBudgetUntilPeriodEnd(false)),
        ],
      ),
    );
  }

  Widget _themeTile() {
    final p = context.palette;
    final isLight = context.watch<AppState>().isLightTheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: p.card,
        borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.palette_outlined, color: p.primaryBlue, size: 22),
              const SizedBox(width: 12),
              Text('المظهر',
                style: TextStyle(color: p.textPrimary,
                  fontWeight: FontWeight.w600, fontSize: 14)),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _themeOption(
                  label: 'الافتراضي',
                  preview: AppPalette.dark,
                  selected: !isLight,
                  onTap: () => context.read<AppState>().setLightTheme(false),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _themeOption(
                  label: 'المشرق',
                  preview: AppPalette.light,
                  selected: isLight,
                  onTap: () => context.read<AppState>().setLightTheme(true),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _themeOption({
    required String label,
    required AppPalette preview,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final p = context.palette;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: preview.background,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? p.primaryBlue : p.divider,
            width: selected ? 2 : 1,
          ),
        ),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _dot(preview.card),
                _dot(preview.primaryBlue),
                _dot(preview.primaryPink),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (selected) ...[
                  Icon(Icons.check_circle, size: 16, color: preview.primaryBlue),
                  const SizedBox(width: 4),
                ],
                Text(label,
                  style: TextStyle(color: preview.textPrimary,
                    fontSize: 13, fontWeight: FontWeight.w700)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _dot(Color c) => Container(
        width: 18,
        height: 18,
        margin: const EdgeInsets.symmetric(horizontal: 3),
        decoration: BoxDecoration(
          color: c,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.grey.withOpacity(0.35)),
        ),
      );

  Widget _lockTile() {
    final p = context.palette;
    final enabled = context.watch<AppState>().lockEnabled;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      decoration: BoxDecoration(color: p.card,
        borderRadius: BorderRadius.circular(14)),
      child: SwitchListTile(
        contentPadding: EdgeInsets.zero,
        activeColor: p.primaryBlue,
        secondary: Icon(Icons.fingerprint,
          color: p.primaryBlue, size: 22),
        title: Text('قفل التطبيق',
          style: TextStyle(color: p.textPrimary,
            fontWeight: FontWeight.w600, fontSize: 14)),
        subtitle: Text('بصمة الإصبع أو رمز قفل الجهاز عند فتح التطبيق',
          style: TextStyle(color: p.textSecondary, fontSize: 12)),
        value: enabled,
        onChanged: _toggleLock,
      ),
    );
  }

  Widget _info({required IconData icon, required String title, required String subtitle}) {
    final p = context.palette;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: p.card,
        borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          Icon(icon, color: p.primaryBlue, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(color: p.textPrimary,
                  fontWeight: FontWeight.w600, fontSize: 14)),
                const SizedBox(height: 2),
                Text(subtitle, style: TextStyle(color: p.textSecondary, fontSize: 12)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
