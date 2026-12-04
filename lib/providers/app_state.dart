import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/constants/app_constants.dart';
import '../services/notification_service.dart';

class AppState extends ChangeNotifier {
  AppState(this._prefs) { _load(); }
  final SharedPreferences _prefs;
  bool _ready = false;
  String? _role;
  int _payDay = 1;
  String _userName = '';
  String? _pin; // null = لم يُنشأ رقم سري للمدير بعد
  bool _lockEnabled = false; // قفل التطبيق بالبصمة/رمز الجهاز
  DateTime? _lastBackupAt;
  bool _lightTheme = false; // false = المظهر الافتراضي، true = المظهر المشرق
  bool _budgetUntilPeriodEnd = true; // true = الأيام المتبقية حتى نهاية الفترة الحالية
  int? _myWalletId; // محفظة المسجّل المختارة
  bool _walletsImported = false; // هل استورد المسجّل قائمة المحافظ؟
  bool _navPinned = false; // الشريط السفلي مثبَّت (لا يختفي)
  bool _navHidden = false; // الشريط السفلي مخفي (يبقى مقبضه)
  bool _navAutoHide = false; // إخفاء الشريط تلقائياً أثناء التمرير

  bool get ready => _ready;
  String? get role => _role;
  bool get roleSelected => _role != null;
  bool get isManager => _role == AppConstants.roleManager;
  bool get isRecorder => _role == AppConstants.roleRecorder;
  int get payDay => _payDay;
  String get userName => _userName;
  String? get pin => _pin;
  bool get hasPin => _pin != null;
  bool get lockEnabled => _lockEnabled;
  DateTime? get lastBackupAt => _lastBackupAt;
  bool get isLightTheme => _lightTheme;
  bool get budgetUntilPeriodEnd => _budgetUntilPeriodEnd;
  int? get myWalletId => _myWalletId;
  bool get walletsImported => _walletsImported;
  bool get navPinned => _navPinned;
  bool get navHidden => _navHidden;
  bool get navAutoHide => _navAutoHide;

  Future<void> _load() async {
    _role = _prefs.getString('role');
    _payDay = _prefs.getInt('pay_day') ?? 1;
    _userName = _prefs.getString('user_name') ?? '';
    // الرقم الافتراضي القديم 1234 يُعتبر غير مُعيَّن، فيُطلب من المدير إنشاء رقمه
    final savedPin = _prefs.getString('pin');
    _pin = (savedPin == null || savedPin == '1234') ? null : savedPin;
    _lockEnabled = _prefs.getBool('app_lock_enabled') ?? false;
    _lightTheme = _prefs.getString('theme_mode') == 'light';
    _budgetUntilPeriodEnd = _prefs.getBool('budget_until_period_end') ?? true;
    _myWalletId = _prefs.getInt('my_wallet_id');
    _walletsImported = _prefs.getBool('wallets_imported') ?? false;
    _navPinned = _prefs.getBool('nav_pinned') ?? false;
    _navHidden = _prefs.getBool('nav_hidden') ?? false;
    _navAutoHide = _prefs.getBool('nav_auto_hide') ?? false;
    _lastBackupAt = DateTime.tryParse(
        _prefs.getString(NotificationService.lastBackupKey) ?? '');
    _ready = true;
    notifyListeners();
  }

  Future<void> setRole(String role) async {
    _role = role;
    await _prefs.setString('role', role);
    notifyListeners();
  }

  Future<void> setPayDay(int day) async {
    _payDay = day.clamp(1, 28);
    await _prefs.setInt('pay_day', _payDay);
    notifyListeners();
    await NotificationService.instance.syncAll(payDay: _payDay);
  }

  Future<void> setUserName(String name) async {
    _userName = name;
    await _prefs.setString('user_name', name);
    notifyListeners();
  }

  Future<void> setPin(String newPin) async {
    _pin = newPin;
    await _prefs.setString('pin', newPin);
    notifyListeners();
  }

  Future<void> setLockEnabled(bool value) async {
    _lockEnabled = value;
    await _prefs.setBool('app_lock_enabled', value);
    notifyListeners();
  }

  /// تبديل المظهر: يُطبَّق فورًا ثم يُحفظ.
  Future<void> setLightTheme(bool value) async {
    _lightTheme = value;
    notifyListeners();
    await _prefs.setString('theme_mode', value ? 'light' : 'dark');
  }

  /// طريقة حساب الأيام المتبقية للميزانية اليومية الآمنة.
  Future<void> setBudgetUntilPeriodEnd(bool value) async {
    _budgetUntilPeriodEnd = value;
    notifyListeners();
    await _prefs.setBool('budget_until_period_end', value);
  }

  /// محفظة المسجّل (null = لم يختر بعد).
  Future<void> setMyWalletId(int? id) async {
    _myWalletId = id;
    if (id == null) {
      await _prefs.remove('my_wallet_id');
    } else {
      await _prefs.setInt('my_wallet_id', id);
    }
    notifyListeners();
  }

  Future<void> setWalletsImported(bool value) async {
    _walletsImported = value;
    await _prefs.setBool('wallets_imported', value);
    notifyListeners();
  }

  /// تثبيت الشريط السفلي: يبقى ظاهراً ولا يختفي بالسحب أو بالتمرير.
  Future<void> setNavPinned(bool value) async {
    _navPinned = value;
    if (value) _navHidden = false;
    notifyListeners();
    await _prefs.setBool('nav_pinned', value);
    if (value) await _prefs.setBool('nav_hidden', false);
  }

  /// إخفاء الشريط السفلي (لا يعمل إن كان مثبَّتاً).
  Future<void> setNavHidden(bool value) async {
    if (value && _navPinned) return;
    _navHidden = value;
    notifyListeners();
    await _prefs.setBool('nav_hidden', value);
  }

  Future<void> setNavAutoHide(bool value) async {
    _navAutoHide = value;
    notifyListeners();
    await _prefs.setBool('nav_auto_hide', value);
  }

  /// يُستدعى بعد حفظ نسخة احتياطية بنجاح.
  Future<void> markBackupDone() async {
    _lastBackupAt = DateTime.now();
    await _prefs.setString(
        NotificationService.lastBackupKey, _lastBackupAt!.toIso8601String());
    notifyListeners();
    await NotificationService.instance
        .syncAll(payDay: _payDay, forceBackup: true);
  }

  Future<void> resetRole() async {
    _role = null;
    await _prefs.remove('role');
    notifyListeners();
  }
}
