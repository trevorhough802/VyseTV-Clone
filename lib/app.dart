import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import 'core/router.dart';
import 'core/theme.dart';

class CinevoraApp extends StatelessWidget {
  const CinevoraApp({super.key, this.googleFonts = true});

  final bool googleFonts;

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Cinevora',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(googleFonts: googleFonts),
      darkTheme: buildTheme(googleFonts: googleFonts),
      themeMode: ThemeMode.dark,
      routerConfig: appRouter,
      scrollBehavior: const AppScrollBehavior(),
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
