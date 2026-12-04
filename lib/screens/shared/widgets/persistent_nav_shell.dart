import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:provider/provider.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/glass.dart';
import '../../../providers/app_state.dart';
import '../../analysis/analysis_screen.dart';
import '../../expenses/expense_history_screen.dart';
import '../../income/income_screen.dart';
import 'expense_entry_sheet.dart';
import 'glass_bottom_nav.dart';

/// مفتاح المتنقّل الرئيسي: يسمح للشريط (الموجود خارج المتنقّل) بفتح الشاشات.
final GlobalKey<NavigatorState> rootNavKey = GlobalKey<NavigatorState>();

/// يتتبّع الشاشة الحالية لإضاءة التبويب المناسب.
final NavTracker navTracker = NavTracker();

/// تسجّله الشاشة الرئيسية: زر «+» فيها يُنفّذ منطقها الكامل (تنبيهات الميزانية اليومية).
Future<void> Function()? homeQuickAddHandler;

class NavTracker extends NavigatorObserver {
  final ValueNotifier<String?> current = ValueNotifier<String?>(null);
  final List<Route<dynamic>> _stack = [];

  void _sync() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final name = _stack.isEmpty ? null : _stack.last.settings.name;
      if (current.value != name) current.value = name;
    });
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PageRoute) {
      _stack.add(route);
      _sync();
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (_stack.remove(route)) _sync();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (_stack.remove(route)) _sync();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final i = oldRoute == null ? -1 : _stack.indexOf(oldRoute);
    if (i >= 0) {
      _stack.removeAt(i);
      if (newRoute is PageRoute) _stack.insert(i, newRoute);
    } else if (newRoute is PageRoute) {
      _stack.add(newRoute);
    }
    _sync();
  }
}

/// غلاف عام يضع الشريط الزجاجي أسفل كل شاشات المدير.
class PersistentNavShell extends StatefulWidget {
  final Widget child;
  const PersistentNavShell({super.key, required this.child});

  @override
  State<PersistentNavShell> createState() => _PersistentNavShellState();
}

class _PersistentNavShellState extends State<PersistentNavShell> {
  bool _scrollHidden = false; // إخفاء مؤقت أثناء التمرير (لا يُحفظ)

  @override
  void initState() {
    super.initState();
    navTracker.current.addListener(_onRouteChanged);
  }

  @override
  void dispose() {
    navTracker.current.removeListener(_onRouteChanged);
    super.dispose();
  }

  void _onRouteChanged() {
    if (_scrollHidden && mounted) setState(() => _scrollHidden = false);
  }

  int _indexFor(String? name) {
    switch (name) {
      case '/':
        return 0;
      case 'tab_income':
        return 1;
      case 'tab_expenses':
        return 2;
      case 'tab_analysis':
        return 3;
      default:
        return -1;
    }
  }

  void _go(int index) {
    final nav = rootNavKey.currentState;
    if (nav == null) return;
    if (index == 0) {
      nav.popUntil((r) => r.isFirst);
      return;
    }
    String name;
    Widget screen;
    if (index == 1) {
      name = 'tab_income';
      screen = const IncomeScreen();
    } else if (index == 2) {
      name = 'tab_expenses';
      screen = const ExpenseHistoryScreen();
    } else {
      name = 'tab_analysis';
      screen = const AnalysisScreen();
    }
    if (navTracker.current.value == name) return;
    // نستبدل الشاشة الحالية بدل تكديس الشاشات؛ والرجوع يعود للرئيسية
    nav.pushAndRemoveUntil(
      MaterialPageRoute(
          settings: RouteSettings(name: name), builder: (_) => screen),
      (r) => r.isFirst,
    );
  }

  Future<void> _quickAdd() async {
    if (navTracker.current.value == '/' && homeQuickAddHandler != null) {
      await homeQuickAddHandler!();
      return;
    }
    final ctx = rootNavKey.currentState?.overlay?.context;
    if (ctx == null || !ctx.mounted) return;
    final result = await ExpenseEntrySheet.show(ctx);
    if (result == null || !ctx.mounted) return;
    final status = result.status;
    if (status != null && status.exceeded) {
      ScaffoldMessenger.maybeOf(ctx)?.showSnackBar(SnackBar(
        backgroundColor: ctx.palette.warning,
        content: Text(
            'تنبيه: تجاوزت سقف ${result.categoryName} — الفائض ${(status.currentTotal - status.cap).toStringAsFixed(0)} ج.م'),
      ));
    }
  }

  void _hide() => context.read<AppState>().setNavHidden(true);

  void _show() {
    final app = context.read<AppState>();
    if (app.navHidden) app.setNavHidden(false);
    if (_scrollHidden) setState(() => _scrollHidden = false);
  }

  void _togglePin() {
    final app = context.read<AppState>();
    app.setNavPinned(!app.navPinned);
  }

  // ضغطة مطوّلة على أيقونة التثبيت: تفعيل/إيقاف الإخفاء التلقائي أثناء التمرير
  void _toggleAutoHide() {
    final app = context.read<AppState>();
    final on = !app.navAutoHide;
    app.setNavAutoHide(on);
    if (!on && _scrollHidden) setState(() => _scrollHidden = false);
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
      duration: const Duration(seconds: 2),
      content: Text(on
          ? 'الإخفاء التلقائي أثناء التمرير: مفعّل'
          : 'الإخفاء التلقائي أثناء التمرير: متوقف'),
    ));
  }

  bool _onScroll(UserScrollNotification n) {
    final app = context.read<AppState>();
    if (!app.navAutoHide || app.navPinned) return false;
    if (n.depth != 0 || n.metrics.axis != Axis.vertical) return false;
    if (n.direction == ScrollDirection.reverse && !_scrollHidden) {
      setState(() => _scrollHidden = true);
    } else if (n.direction == ScrollDirection.forward && _scrollHidden) {
      setState(() => _scrollHidden = false);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    // الشريط للمدير فقط، ولا يظهر في الشاشة التمهيدية أو اختيار الدور
    if (!(app.ready && app.roleSelected && app.isManager)) return widget.child;

    final keyboardOpen = MediaQuery.of(context).viewInsets.bottom > 0;
    final autoHidden = app.navAutoHide && _scrollHidden;
    final hidden = !app.navPinned && (app.navHidden || autoHidden);

    Widget slot;
    if (keyboardOpen) {
      // نخفيه مع لوحة المفاتيح حتى لا يغطي حقول الإدخال
      slot = const SizedBox(width: double.infinity);
    } else if (hidden) {
      slot = GlassNavHandle(onShow: _show);
    } else {
      slot = ValueListenableBuilder<String?>(
        valueListenable: navTracker.current,
        builder: (_, name, __) => GlassBottomNav(
          currentIndex: _indexFor(name),
          onTap: _go,
          onAddTap: _quickAdd,
          pinned: app.navPinned,
          onHide: _hide,
          onTogglePin: _togglePin,
          onPinLongPress: _toggleAutoHide,
        ),
      );
    }

    // الشريط يأخذ حيّز الحافة السفلية بنفسه، فنزيلها من الشاشات فوقه
    final body = NotificationListener<UserScrollNotification>(
      onNotification: _onScroll,
      child: keyboardOpen
          ? widget.child
          : MediaQuery.removePadding(
              context: context, removeBottom: true, child: widget.child),
    );

    return GlassBackground(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: body),
          ClipRect(
            child: AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: slot,
            ),
          ),
        ],
      ),
    );
  }
}
