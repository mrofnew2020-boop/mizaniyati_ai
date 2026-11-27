import 'dart:convert';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// تذكير شهري مخصص (فاتورة أو قسط...) يتكرر كل شهر في اليوم المحدد.
class ReminderItem {
  final int id;
  final String title;
  final int day; // من 1 إلى 28

  const ReminderItem({required this.id, required this.title, required this.day});

  Map<String, dynamic> toJson() => {'id': id, 'title': title, 'day': day};

  factory ReminderItem.fromJson(Map<String, dynamic> j) => ReminderItem(
        id: (j['id'] as num).toInt(),
        title: j['title'] as String,
        day: (j['day'] as num).toInt(),
      );
}

/// الإشعارات المحلية: تذكير يوم الراتب، تذكير النسخ الاحتياطي، وتذكيرات الفواتير.
class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  static const String lastBackupKey = 'last_backup_at';
  static const String _paydayKey = 'rem_payday_enabled';
  static const String _backupKey = 'rem_backup_enabled';
  static const String _customKey = 'rem_custom';

  static const int _paydayId = 1001;
  static const int _backupId = 1002;
  static const int _testId = 1999;
  static const int _customBase = 3000;

  static const int _backupAfterDays = 7; // التذكير بعد آخر نسخة بـ 7 أيام
  static const int _reminderHour = 9; // التذكيرات الشهرية الساعة 9 صباحاً
  static const int _backupHour = 10; // تذكير النسخة الساعة 10 صباحاً

  static const NotificationDetails _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'mizaniyati_reminders',
      'تذكيرات ميزانيتي',
      channelDescription: 'تذكيرات يوم الراتب والفواتير والنسخ الاحتياطي',
      importance: Importance.high,
      priority: Priority.high,
    ),
  );

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  SharedPreferences? _prefs;
  bool _ready = false;

  Future<void> init(SharedPreferences prefs) async {
    _prefs = prefs;
    if (_ready) return;
    tzdata.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Africa/Cairo'));
    await _plugin.initialize(const InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    ));
    _ready = true;
  }

  // ---------- الإعدادات ----------

  bool get paydayEnabled => _prefs?.getBool(_paydayKey) ?? false;
  bool get backupEnabled => _prefs?.getBool(_backupKey) ?? false;

  List<ReminderItem> get customReminders {
    final raw = _prefs?.getString(_customKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((e) => ReminderItem.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> setPaydayEnabled(bool value, {required int payDay}) async {
    await _prefs?.setBool(_paydayKey, value);
    await syncAll(payDay: payDay);
  }

  Future<void> setBackupEnabled(bool value, {required int payDay}) async {
    await _prefs?.setBool(_backupKey, value);
    await syncAll(payDay: payDay);
  }

  Future<void> addCustom(String title, int day, {required int payDay}) async {
    final items = customReminders;
    final nextId = items.isEmpty
        ? _customBase
        : items.map((e) => e.id).reduce((a, b) => a > b ? a : b) + 1;
    final safeDay = day < 1 ? 1 : (day > 28 ? 28 : day);
    items.add(ReminderItem(id: nextId, title: title, day: safeDay));
    await _saveCustom(items);
    await syncAll(payDay: payDay);
  }

  Future<void> removeCustom(int id, {required int payDay}) async {
    final items = customReminders..removeWhere((e) => e.id == id);
    await _saveCustom(items);
    try {
      await _plugin.cancel(id);
    } catch (_) {}
    await syncAll(payDay: payDay);
  }

  Future<void> _saveCustom(List<ReminderItem> items) async {
    await _prefs?.setString(
        _customKey, jsonEncode(items.map((e) => e.toJson()).toList()));
  }

  // ---------- الصلاحية والتجربة ----------

  /// يطلب صلاحية الإشعارات (أندرويد 13+). يرجع false إذا رفضها المستخدم.
  Future<bool> requestPermission() async {
    if (!_ready) return false;
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    final granted = await android?.requestNotificationsPermission();
    return granted ?? true;
  }

  Future<void> showTest() async {
    if (!_ready) return;
    await _plugin.show(
        _testId, 'تجربة التذكيرات ✓', 'الإشعارات تعمل على هذا الجهاز', _details);
  }

  // ---------- الجدولة ----------

  /// يعيد جدولة كل التذكيرات حسب الإعدادات المحفوظة.
  Future<void> syncAll({required int payDay, bool forceBackup = false}) async {
    final prefs = _prefs;
    if (!_ready || prefs == null) return;
    try {
      // يوم الراتب
      if (paydayEnabled) {
        await _scheduleMonthly(
          _paydayId,
          'يوم الراتب 💰',
          'سجّل دخل هذا الشهر وراجع ميزانيتك',
          payDay,
        );
      } else {
        await _plugin.cancel(_paydayId);
      }

      // النسخ الاحتياطي
      if (backupEnabled) {
        await _scheduleBackupReminder(prefs, force: forceBackup);
      } else {
        await _plugin.cancel(_backupId);
      }

      // التذكيرات المخصصة
      final items = customReminders;
      final pending = await _plugin.pendingNotificationRequests();
      for (final p in pending) {
        if (p.id >= _customBase && !items.any((i) => i.id == p.id)) {
          await _plugin.cancel(p.id);
        }
      }
      for (final i in items) {
        await _scheduleMonthly(
            i.id, 'تذكير: ${i.title}', 'موعد ${i.title} هذا الشهر', i.day);
      }
    } catch (_) {
      // فشل الإشعارات لا يجب أن يوقف التطبيق
    }
  }

  tz.TZDateTime _nextMonthly(int day) {
    final now = tz.TZDateTime.now(tz.local);
    var d = tz.TZDateTime(tz.local, now.year, now.month, day, _reminderHour);
    if (!d.isAfter(now)) {
      var y = now.year;
      var m = now.month + 1;
      if (m > 12) {
        m = 1;
        y++;
      }
      d = tz.TZDateTime(tz.local, y, m, day, _reminderHour);
    }
    return d;
  }

  Future<void> _scheduleMonthly(
      int id, String title, String body, int day) async {
    await _plugin.zonedSchedule(
      id,
      title,
      body,
      _nextMonthly(day),
      _details,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      matchDateTimeComponents: DateTimeComponents.dayOfMonthAndTime,
    );
  }

  Future<void> _scheduleBackupReminder(SharedPreferences prefs,
      {required bool force}) async {
    final pending = await _plugin.pendingNotificationRequests();
    final alreadyScheduled = pending.any((p) => p.id == _backupId);
    if (alreadyScheduled && !force) return;

    final now = tz.TZDateTime.now(tz.local);
    final last = DateTime.tryParse(prefs.getString(lastBackupKey) ?? '');
    final base = last == null
        ? now.add(const Duration(days: 1))
        : tz.TZDateTime.from(last, tz.local)
            .add(const Duration(days: _backupAfterDays));

    var when = tz.TZDateTime(tz.local, base.year, base.month, base.day, _backupHour);
    if (!when.isAfter(now)) {
      final tomorrow = now.add(const Duration(days: 1));
      when = tz.TZDateTime(
          tz.local, tomorrow.year, tomorrow.month, tomorrow.day, _backupHour);
    }

    await _plugin.zonedSchedule(
      _backupId,
      'نسخة احتياطية 💾',
      'مضى وقت على آخر نسخة احتياطية. صدّر نسخة لتحمي بياناتك.',
      when,
      _details,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    );
  }
}
