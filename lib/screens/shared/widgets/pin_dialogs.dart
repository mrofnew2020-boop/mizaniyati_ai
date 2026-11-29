import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_palette.dart';

enum PinCheck { ok, forgot, cancel }

const int kMinPinLength = 4;

/// أرقام يسهل تخمينها: 1234 أو 4321 أو أرقام مكررة مثل 0000.
bool isWeakPin(String p) =>
    p == '1234' || p == '4321' || RegExp(r'^(\d)\1+$').hasMatch(p);

/// يطلب إدخال الرقم السري ويقارنه بـ [expected].
Future<PinCheck> showEnterPinDialog(
  BuildContext context, {
  required String expected,
  String title = 'الرقم السري للمدير',
  bool allowForgot = true,
}) async {
  final r = await showDialog<PinCheck>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _EnterPinDialog(
        expected: expected, title: title, allowForgot: allowForgot),
  );
  return r ?? PinCheck.cancel;
}

/// ينشئ رقماً سرياً جديداً (إدخال + تأكيد). يرجع الرقم أو null عند الإلغاء.
Future<String?> showCreatePinDialog(
  BuildContext context, {
  String title = 'إنشاء رقم سري للمدير',
}) {
  return showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _CreatePinDialog(title: title),
  );
}

class _EnterPinDialog extends StatefulWidget {
  final String expected;
  final String title;
  final bool allowForgot;
  const _EnterPinDialog({
    required this.expected,
    required this.title,
    required this.allowForgot,
  });

  @override
  State<_EnterPinDialog> createState() => _EnterPinDialogState();
}

class _EnterPinDialogState extends State<_EnterPinDialog> {
  // لوحة الألوان الحالية حسب المظهر المختار
  AppPalette get pal => context.palette;
  final TextEditingController _ctrl = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    if (_ctrl.text == widget.expected) {
      Navigator.pop(context, PinCheck.ok);
      return;
    }
    setState(() {
      _error = 'الرقم السري غير صحيح';
      _ctrl.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: pal.cardElevated,
      title: Text(widget.title,
          style: TextStyle(color: pal.textPrimary)),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        obscureText: true,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        onSubmitted: (_) => _submit(),
        decoration: InputDecoration(
          hintText: 'أدخل الرقم السري',
          prefixIcon: const Icon(Icons.lock_outline),
          errorText: _error,
        ),
      ),
      actions: [
        if (widget.allowForgot)
          TextButton(
            onPressed: () => Navigator.pop(context, PinCheck.forgot),
            child: const Text('نسيت الرقم؟'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context, PinCheck.cancel),
          child: const Text('إلغاء'),
        ),
        TextButton(onPressed: _submit, child: const Text('دخول')),
      ],
    );
  }
}

class _CreatePinDialog extends StatefulWidget {
  final String title;
  const _CreatePinDialog({required this.title});

  @override
  State<_CreatePinDialog> createState() => _CreatePinDialogState();
}

class _CreatePinDialogState extends State<_CreatePinDialog> {
  // لوحة الألوان الحالية حسب المظهر المختار
  AppPalette get pal => context.palette;
  final TextEditingController _pin = TextEditingController();
  final TextEditingController _confirm = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _pin.dispose();
    _confirm.dispose();
    super.dispose();
  }

  void _submit() {
    final p = _pin.text;
    if (p.length < kMinPinLength) {
      setState(() => _error = 'الرقم السري يجب ألا يقل عن $kMinPinLength أرقام');
      return;
    }
    if (isWeakPin(p)) {
      setState(() =>
          _error = 'اختر رقماً أصعب في التخمين (ليس 1234 ولا أرقاماً مكررة)');
      return;
    }
    if (p != _confirm.text) {
      setState(() => _error = 'الرقمان غير متطابقين');
      return;
    }
    Navigator.pop(context, p);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: pal.cardElevated,
      title: Text(widget.title,
          style: TextStyle(color: pal.textPrimary)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _pin,
            autofocus: true,
            obscureText: true,
            maxLength: 8,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(
              labelText: 'الرقم السري',
              counterText: '',
              prefixIcon: Icon(Icons.lock_outline),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _confirm,
            obscureText: true,
            maxLength: 8,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: 'تأكيد الرقم السري',
              counterText: '',
              prefixIcon: const Icon(Icons.lock_outline),
              errorText: _error,
              errorMaxLines: 3,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('إلغاء'),
        ),
        TextButton(onPressed: _submit, child: const Text('حفظ')),
      ],
    );
  }
}
