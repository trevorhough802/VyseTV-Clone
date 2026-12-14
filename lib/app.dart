import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/profiles.dart';
import 'core/router.dart';
import 'core/theme.dart';
import 'features/profiles/whos_watching.dart';

class CinevoraApp extends ConsumerWidget {
  const CinevoraApp({super.key, this.googleFonts = true});

  final bool googleFonts;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gate = ref.watch(profileGateProvider) != ProfileGate.hidden;
    return MaterialApp.router(
      title: 'Cinevora',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(googleFonts: googleFonts),
      darkTheme: buildTheme(googleFonts: googleFonts),
      themeMode: ThemeMode.dark,
      routerConfig: appRouter,
      scrollBehavior: const AppScrollBehavior(),
      // "Who's watching?" covers the app without replacing it, so pages
      // keep their state; TickerMode pauses their motion and trailers.
      builder: (context, child) => Stack(
        children: [
          TickerMode(
            enabled: !gate,
            child: ExcludeFocus(
              excluding: gate,
              child: ExcludeSemantics(excluding: gate, child: child!),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              ignoring: !gate,
              child: AnimatedSwitcher(
                duration: Motion.slow,
                switchInCurve: Motion.emphasized,
                child: gate
                    ? const WhosWatchingHost()
                    : const SizedBox.shrink(),
              ),
            ),
          ),
        ],
      ),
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
