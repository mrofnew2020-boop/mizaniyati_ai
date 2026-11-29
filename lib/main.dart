import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'core/db/database_helper.dart';
import 'core/theme/app_palette.dart';
import 'providers/app_state.dart';
import 'providers/category_provider.dart';
import 'providers/expense_provider.dart';
import 'providers/income_provider.dart';
import 'providers/profile_provider.dart';
import 'services/notification_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  final isLight = prefs.getString('theme_mode') == 'light';
  SystemChrome.setSystemUIOverlayStyle(
      (isLight ? AppPalette.light : AppPalette.dark).systemOverlay);
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  await DatabaseHelper.instance.database;
  try {
    await NotificationService.instance.init(prefs);
    unawaited(NotificationService.instance
        .syncAll(payDay: prefs.getInt('pay_day') ?? 1));
  } catch (_) {
    // الإشعارات اختيارية: لا نوقف التطبيق إن فشلت تهيئتها
  }
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AppState(prefs)),
        ChangeNotifierProvider(create: (_) => ProfileProvider()),
        ChangeNotifierProvider(create: (_) => CategoryProvider()),
        ChangeNotifierProvider(create: (_) => IncomeProvider()),
        ChangeNotifierProvider(create: (_) => ExpenseProvider()),
      ],
      child: const MizaniyatiApp(),
    ),
  );
}
