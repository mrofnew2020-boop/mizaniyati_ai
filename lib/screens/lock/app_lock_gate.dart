import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_constants.dart';
import '../../providers/app_state.dart';
import '../../services/app_lock_service.dart';
import '../shared/widgets/gradient_button.dart';

/// يغطي التطبيق بشاشة قفل عند التشغيل وعند العودة من الخلفية
/// بعد مدة تتجاوز [AppConstants.lockTimeoutSeconds] ثانية.
class AppLockGate extends StatefulWidget {
  final Widget child;
  const AppLockGate({super.key, required this.child});

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate>
    with WidgetsBindingObserver {
  final AppLockService _lock = AppLockService();

  bool _started = false; // هل قرأنا الإعدادات وبدأنا؟
  bool _locked = true; // مقفل عند التشغيل حتى ينجح التحقق
  bool _authBusy = false;
  DateTime? _pausedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      if (!AppLockService.busy) _pausedAt ??= DateTime.now();
      return;
    }
    if (state != AppLifecycleState.resumed) return;

    final pausedAt = _pausedAt;
    _pausedAt = null;
    if (pausedAt == null || _locked || AppLockService.busy) return;
    if (!context.read<AppState>().lockEnabled) return;

    final away = DateTime.now().difference(pausedAt).inSeconds;
    if (away >= AppConstants.lockTimeoutSeconds) {
      setState(() => _locked = true);
      _authenticate();
    }
  }

  Future<void> _authenticate() async {
    if (_authBusy) return;
    setState(() => _authBusy = true);

    bool ok;
    if (!await _lock.isDeviceSupported()) {
      // الجهاز بلا قفل شاشة ولا بصمة: لا يمكن طلب التحقق، فلا نحبس المستخدم.
      ok = true;
    } else {
      ok = await _lock.authenticate(reason: 'أكّد هويتك لفتح ميزانيتي AI');
    }

    if (!mounted) return;
    setState(() {
      _authBusy = false;
      if (ok) {
        _locked = false;
        _pausedAt = null;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();

    if (app.ready && !_started) {
      _started = true;
      if (app.lockEnabled) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _authenticate());
      } else {
        _locked = false;
      }
    }

    final showLock = app.ready && app.lockEnabled && _locked;

    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (showLock)
          Positioned.fill(
            child: _LockScreen(busy: _authBusy, onUnlock: _authenticate),
          ),
      ],
    );
  }
}

class _LockScreen extends StatelessWidget {
  final bool busy;
  final VoidCallback onUnlock;
  const _LockScreen({required this.busy, required this.onUnlock});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 96,
                  height: 96,
                  decoration: const BoxDecoration(
                    gradient: AppColors.primaryGradient,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.lock_outline,
                      color: Colors.white, size: 44),
                ),
                const SizedBox(height: 20),
                const Text(
                  AppConstants.appName,
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'التطبيق مقفل',
                  style: TextStyle(color: AppColors.textSecondary, fontSize: 14),
                ),
                const SizedBox(height: 32),
                GradientButton(
                  label: 'فتح القفل',
                  icon: Icons.fingerprint,
                  loading: busy,
                  onPressed: onUnlock,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
