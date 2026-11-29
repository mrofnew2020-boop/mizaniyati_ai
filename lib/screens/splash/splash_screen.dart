import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';

class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              width: 60, height: 60,
              child: CircularProgressIndicator(
                color: p.primaryBlue, strokeWidth: 2.5),
            ),
            const SizedBox(height: 24),
            Text('ميزانيتي AI',
              style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800,
                color: p.textPrimary)),
          ],
        ),
      ),
    );
  }
}
