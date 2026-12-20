// Keep flutter/cupertino.dart for Flutter 3.41 compatibility while CI runs 3.50.
// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'home_screen.dart';

void main() {
  runApp(const HanassikApp());
}

class HanassikApp extends StatelessWidget {
  const HanassikApp({super.key});

  static const _primaryColor = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF2F6B4F),
    darkColor: Color(0xFF78CDA2),
  );
  static const _primaryContrastingColor = CupertinoDynamicColor.withBrightness(
    color: CupertinoColors.white,
    darkColor: Color(0xFF0D100E),
  );
  static const _barBackgroundColor = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFF7F7F2),
    darkColor: Color(0xFF1B1F1C),
  );
  static const _scaffoldBackgroundColor = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFF7F7F2),
    darkColor: Color(0xFF0D100E),
  );

  @override
  Widget build(BuildContext context) {
    return const CupertinoApp(
      title: '하나씩',
      debugShowCheckedModeBanner: false,
      localizationsDelegates: [
        // ignore: deprecated_member_use
        GlobalCupertinoLocalizations.delegate,
        // ignore: deprecated_member_use
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      supportedLocales: [
        Locale('ko'),
        Locale('en'),
      ],
      theme: CupertinoThemeData(
        primaryColor: _primaryColor,
        primaryContrastingColor: _primaryContrastingColor,
        barBackgroundColor: _barBackgroundColor,
        scaffoldBackgroundColor: _scaffoldBackgroundColor,
        applyThemeToAll: true,
      ),
      home: HomeScreen(),
    );
  }
}
