import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/router.dart';
import 'core/settings.dart';
import 'core/theme.dart';

class CinevoraApp extends ConsumerWidget {
  const CinevoraApp({super.key, this.googleFonts = true});

  final bool googleFonts;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reduceMotion = ref.watch(
      settingsProvider.select((s) => s.reduceMotion),
    );
    return MaterialApp.router(
      title: 'Cinevora',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(googleFonts: googleFonts),
      darkTheme: buildTheme(googleFonts: googleFonts),
      themeMode: ThemeMode.dark,
      routerConfig: appRouter,
      scrollBehavior: const AppScrollBehavior(),
      builder: (context, child) =>
          ReduceMotionScope(enabled: reduceMotion, child: child!),
    );
  }
}

/// Lets every list be dragged with the mouse as well as touch and
/// trackpad, so horizontal rows (cast, shelves, chips) scroll on desktop.
class AppScrollBehavior extends MaterialScrollBehavior {
  const AppScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => PointerDeviceKind.values.toSet();
}

/// Folds the in-app "Reduce motion" setting into the OS accessibility flag
/// ([MediaQueryData.disableAnimations]) for everything below it. Widgets
/// then check one thing, `context.reduceMotion`, and honour both; Flutter's
/// own widgets that read the flag (e.g. some progress and ink effects)
/// follow along for free.
class ReduceMotionScope extends StatelessWidget {
  const ReduceMotionScope({
    super.key,
    required this.enabled,
    required this.child,
  });
  final bool enabled;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.maybeOf(context);
    if (!enabled || mq == null || mq.disableAnimations) return child;
    return MediaQuery(data: mq.copyWith(disableAnimations: true), child: child);
  }
}
