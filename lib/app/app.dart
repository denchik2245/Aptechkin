import 'package:aptechka/app/router.dart';
import 'package:aptechka/core/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

class AptechkaApp extends StatelessWidget {
  const AptechkaApp({super.key});

  @override
  Widget build(BuildContext context) {
    // Light theme and the phone's own text size only, for now: «Оформление»
    // (theme and text size, 1159:24373) comes back in a later update
    // (decision of the user 2026-12-02). `AppSettings.appearance` and
    // `textScale` are kept, but not applied.
    return MaterialApp.router(
      title: 'Аптечкин',
      locale: const Locale('ru'),
      supportedLocales: const [Locale('ru')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: ThemeMode.light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
      routerConfig: appRouter,
    );
  }
}
