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
    );
  }
}
