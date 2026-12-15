// ignore_for_file: invalid_use_of_visible_for_testing_member
// Renders key screens to PNGs for design review (not part of CI).
//   flutter test test_screens --update-goldens
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cinevora/core/router.dart';
import 'package:cinevora/widgets/effects.dart';
import 'package:cinevora/widgets/media_cards.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test/app_test.dart' as app;
import '../test/source_picker_test.dart' as picker;

Future<void> _loadFonts() async {
  Future<void> load(String family, List<String> files) async {
    final l = FontLoader(family);
    for (final f in files) {
      l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
    }
    await l.load();
  }

  final flutterRoot =
      Platform.environment['FLUTTER_ROOT'] ?? '/opt/flutter-sdk/flutter';
  await load('MaterialIcons', [
    '$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  ]);
  final fonts = Directory('assets/fonts')
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.ttf'));
  await load('Inter', [
    for (final f in fonts)
      if (!f.path.contains('Display')) f.path,
  ]);
  await load('InterDisplay', [
    for (final f in fonts)
      if (f.path.contains('Display')) f.path,
  ]);
  // Fallback family used when the theme has none yet.
  await load('Roboto', [
    for (final f in fonts)
      if (!f.path.contains('Display')) f.path,
  ]);
}

final _cache = <String, ui.Image>{};

ui.Image _art(String url) => _cache.putIfAbsent(url, () {
  final h = url.hashCode;
  final poster = url.contains('/p');
  final w = poster ? 400 : 1280;
  final ht = poster ? 600 : 720;
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  final hue = (h % 360).toDouble();
  final a = HSLColor.fromAHSL(1, hue, 0.45, 0.32).toColor();
  final b = HSLColor.fromAHSL(1, (hue + 50) % 360, 0.55, 0.12).toColor();
  c.drawRect(
    Rect.fromLTWH(0, 0, w.toDouble(), ht.toDouble()),
    Paint()
      ..shader = ui.Gradient.linear(
        Offset.zero,
        Offset(w.toDouble(), ht.toDouble()),
        [a, b],
      ),
  );
  for (var i = 0; i < 5; i++) {
    c.drawCircle(
      Offset(((h >> i) % w).toDouble(), ((h >> (i + 3)) % ht).toDouble()),
      (60 + (h >> i) % 200).toDouble(),
      Paint()..color = Colors.white.withValues(alpha: 0.05),
    );
  }
  return rec.endRecording().toImageSync(w, ht);
});

Future<void> shot(WidgetTester tester, String name) async {
  await app.settle(tester);
  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('out/$name.png'),
  );
}

void main() {
  setUpAll(() async {
    await _loadFonts();
    NetImage.debugBuilder = (url, fit) => RawImage(image: _art(url), fit: fit);
    AmbientArtwork.debugBuilder = (url) =>
        RawImage(image: _art(url), fit: BoxFit.cover);
  });

  for (final (label, size) in [
    ('desktop', const Size(1440, 900)),
    ('phone', const Size(390, 844)),
  ]) {
    testWidgets('$label screens', (tester) async {
      await app.pumpApp(
        tester,
        size,
        withAddons: true,
        recentSearches: const ['blade runner', 'severance', 'dune'],
      );
      appRouter.go('/home');
      await shot(tester, '$label-home');
      await tester.drag(
        find.byType(CustomScrollView).first,
        Offset(0, -size.height * 0.75),
      );
      await shot(tester, '$label-home-rows');
      await tester.drag(
        find.byType(CustomScrollView).first,
        Offset(0, size.height * 0.75),
      );
      appRouter.go('/discover');
      await shot(tester, '$label-discover');
      appRouter.go('/search');
      await shot(tester, '$label-search');
      appRouter.go('/library');
      await shot(tester, '$label-library');
      appRouter.go('/settings');
      await shot(tester, '$label-settings');
      await tester.tap(find.text('Stremio addons').first);
      await shot(tester, '$label-settings-addons');
      if (label == 'phone') {
        Navigator.of(tester.element(find.text('Addon manifest URL').first))
            .pop();
        await app.settle(tester);
        await tester.scrollUntilVisible(
          find.text('Player'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
      }
      await tester.tap(find.text('Player').first);
      await shot(tester, '$label-settings-player');
      if (label == 'desktop') {
        await tester.tap(find.text('Streaming').first);
        await shot(tester, '$label-settings-streaming');
      }
      if (label == 'phone') {
        Navigator.of(tester.element(find.text('Start and buffering').first))
            .pop();
        await app.settle(tester);
      }
      appRouter.push('/title/series/tt7');
      await shot(tester, '$label-details');
      await tester.drag(
        find.byType(CustomScrollView).last,
        Offset(0, -size.height * 0.9),
      );
      await shot(tester, '$label-details-rows');
      appRouter.pop();
      await app.settle(tester);
      await tester.pumpWidget(const SizedBox());
      await app.settle(tester);
    });
  }

  for (final (label, size) in [
    ('desktop', const Size(1440, 900)),
    ('phone', const Size(390, 844)),
  ]) {
    testWidgets('$label source picker', (tester) async {
      await picker.openPicker(tester, size: size);
      await tester.tap(find.text('Show'));
      await shot(tester, '$label-sources');
      await tester.pumpWidget(const SizedBox());
      await app.settle(tester);
    });
  }
}
