import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';

/// غلاف بسيط حول local_auth: بصمة/وجه أو رمز قفل الجهاز كبديل.
class AppLockService {
  AppLockService();

  final LocalAuthentication _auth = LocalAuthentication();

  /// true أثناء ظهور نافذة التحقق (حتى لا يُعتبر ذلك خروجاً من التطبيق).
  static bool busy = false;

  /// هل الجهاز فيه بصمة أو قفل شاشة (رمز/نمط/كلمة مرور)؟
  Future<bool> isDeviceSupported() async {
    try {
      return await _auth.isDeviceSupported();
    } on PlatformException {
      return false;
    }
  }

  /// يطلب التحقق من هوية المستخدم. يرجع true عند النجاح فقط.
  Future<bool> authenticate({required String reason}) async {
    busy = true;
    try {
      return await _auth.authenticate(
        localizedReason: reason,
        options: const AuthenticationOptions(
          stickyAuth: true,
          biometricOnly: false,
        ),
      );
    } on PlatformException {
      return false;
    } finally {
      busy = false;
    }
  }
}
