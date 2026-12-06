import 'package:aptechka/app/router.dart';
import 'package:aptechka/core/theme/app_theme.dart';
import 'package:aptechka/core/widgets/frame_meter.dart';
import 'package:aptechka/features/accounts/application/cloud_sync_controller.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
        data: _withTopGap(
          MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        ),
        child: _CloudSyncKeeper(
          child: frameMeterRequested ? FrameMeter(child: child!) : child!,
        ),
      ),
      routerConfig: appRouter,
    );
  }
}

/// Keeps the account's kits in sync whichever screen is open: the sync
/// runs while someone listens to it.
class _CloudSyncKeeper extends ConsumerWidget {
  const _CloudSyncKeeper({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(cloudSyncProvider, (_, _) {});
    return child;
  }
}

/// In Figma the nav bars sit under the iPhone status bar, and on a phone
/// `SafeArea` keeps that gap. In a browser tab the page starts right under
/// the address bar with no top inset, and the round buttons touched the top
/// edge. Not in Figma: there the web version gets a 12 pt gap instead.
const webTopGap = 12.0;

MediaQueryData _withTopGap(MediaQueryData data) {
  if (!kIsWeb || data.padding.top > 0) return data;
  return data.copyWith(
    padding: data.padding.copyWith(top: webTopGap),
    viewPadding: data.viewPadding.copyWith(top: webTopGap),
  );
}
