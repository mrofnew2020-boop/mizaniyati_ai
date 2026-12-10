import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../core/utils/date_helper.dart';
import 'alerts_service.dart';

/// سبب إخفاء تنبيه عن الشاشة الرئيسية.
enum AlertHideReason { dismissed, snoozed, muted }

/// يحفظ حالة التنبيهات (مغلق / مؤجَّل / نوع مكتوم) في SharedPreferences.
///
/// - الإغلاق يخص نفس الحالة فقط: يعود التنبيه إن ارتفعت خطورته،
///   أو بدأت فترة جديدة (وتنبيه الميزانية اليومية يتجدد كل يوم).
/// - التأجيل يعود عند انتهاء المدة، أو إن ارتفعت الخطورة.
/// - الكتم يخفي كل تنبيهات النوع إلى أن يُلغى الكتم.
class AlertPrefsService {
  AlertPrefsService._(this._prefs) {
    _load();
  }

  static const _storageKey = 'alert_states_v1';
  static const dailyType = 'daily_budget';

  final SharedPreferences _prefs;
  final Map<String, Map<String, dynamic>> _dismissed = {};
  final Map<String, Map<String, dynamic>> _snoozed = {};
  final Set<String> _muted = {};

  static Future<AlertPrefsService> open() async =>
      AlertPrefsService._(await SharedPreferences.getInstance());

  void _load() {
    final raw = _prefs.getString(_storageKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final data = jsonDecode(raw);
      if (data is! Map) return;
      _readMap(data['dismissed'], _dismissed);
      _readMap(data['snoozed'], _snoozed);
      final m = data['muted'];
      if (m is List) _muted.addAll(m.whereType<String>());
    } catch (_) {
      // بيانات تالفة: نبدأ من الصفر دون التأثير على بقية التطبيق.
    }
  }

  static void _readMap(dynamic src, Map<String, Map<String, dynamic>> out) {
    if (src is! Map) return;
    src.forEach((k, v) {
      if (k is String && v is Map) out[k] = Map<String, dynamic>.from(v);
    });
  }

  Future<void> _save() => _prefs.setString(
        _storageKey,
        jsonEncode({
          'dismissed': _dismissed,
          'snoozed': _snoozed,
          'muted': _muted.toList(),
        }),
      );

  /// نطاق الإغلاق: اليوم لتنبيه الميزانية اليومية، وإلا بداية الفترة الحالية.
  static String _scopeFor(String type, DateTime now, DateTime periodStart) =>
      DateHelper.toDbDate(type == dailyType ? now : periodStart);

  Set<String> get mutedTypes => Set.unmodifiable(_muted);

  DateTime? snoozedUntil(String key) {
    final s = _snoozed[key];
    if (s == null) return null;
    return DateTime.tryParse('${s['until']}');
  }

  /// سبب إخفاء التنبيه الآن، أو null إن كان يجب عرضه.
  AlertHideReason? hiddenReason(
      AlertItem a, DateTime now, DateTime periodStart) {
    if (a.type.isNotEmpty && _muted.contains(a.type)) {
      return AlertHideReason.muted;
    }
    if (a.key.isEmpty) return null;
    final sev = a.severity.index;

    final s = _snoozed[a.key];
    if (s != null) {
      final until = DateTime.tryParse('${s['until']}');
      final savedSev = (s['sev'] as num?)?.toInt() ?? 0;
      if (until != null && until.isAfter(now) && savedSev >= sev) {
        return AlertHideReason.snoozed;
      }
    }

    final d = _dismissed[a.key];
    if (d != null) {
      final savedSev = (d['sev'] as num?)?.toInt() ?? 0;
      if (d['scope'] == _scopeFor(a.type, now, periodStart) &&
          savedSev >= sev) {
        return AlertHideReason.dismissed;
      }
    }
    return null;
  }

  Future<void> dismiss(AlertItem a, DateTime now, DateTime periodStart) {
    _snoozed.remove(a.key);
    _dismissed[a.key] = {
      'sev': a.severity.index,
      'scope': _scopeFor(a.type, now, periodStart),
      'type': a.type,
    };
    return _save();
  }

  Future<void> snooze(AlertItem a, DateTime until) {
    _dismissed.remove(a.key);
    _snoozed[a.key] = {
      'sev': a.severity.index,
      'until': until.toIso8601String(),
      'type': a.type,
    };
    return _save();
  }

  /// يلغي الإغلاق والتأجيل لهذا التنبيه.
  Future<void> restore(String key) {
    _dismissed.remove(key);
    _snoozed.remove(key);
    return _save();
  }

  Future<void> mute(String type) {
    if (type.isEmpty) return Future.value();
    _muted.add(type);
    return _save();
  }

  Future<void> unmute(String type) {
    _muted.remove(type);
    return _save();
  }

  /// تنظيف الحالات المنتهية (تأجيل انتهى، أو إغلاق من فترة/يوم سابق).
  Future<void> prune(DateTime now, DateTime periodStart) async {
    var changed = false;

    _snoozed.removeWhere((_, s) {
      final until = DateTime.tryParse('${s['until']}');
      final expired = until == null || !until.isAfter(now);
      if (expired) changed = true;
      return expired;
    });

    _dismissed.removeWhere((_, d) {
      final type = '${d['type'] ?? ''}';
      final stale = d['scope'] != _scopeFor(type, now, periodStart);
      if (stale) changed = true;
      return stale;
    });

    if (changed) await _save();
  }

  /// اسم عربي لنوع التنبيه (لقائمة الأنواع المكتومة).
  static String typeLabel(String type) {
    switch (type) {
      case dailyType:
        return 'الميزانية اليومية';
      case 'income_ratio':
        return 'نسبة الصرف من الدخل';
      case 'cap':
        return 'سقوف التصنيفات';
      case 'spike':
        return 'ارتفاع غير معتاد في المصروفات الثابتة';
      default:
        return type;
    }
  }
}
