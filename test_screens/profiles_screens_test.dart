// ignore_for_file: invalid_use_of_visible_for_testing_member
// Renders the viewer profile screens (Who's watching, PIN pad, switcher,
// Manage profiles) to PNGs for design review (not part of CI).
//   flutter test test_screens --update-goldens
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cinevora/core/profiles.dart';
import 'package:cinevora/core/router.dart';
import 'package:cinevora/widgets/effects.dart';
import 'package:cinevora/widgets/media_cards.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test/app_test.dart' as app;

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
    testWidgets('$label profile screens', (tester) async {
      await app.pumpApp(tester, size);
      final c = ProviderScope.containerOf(
        tester.element(find.byType(MaterialApp)),
      );
      final n = c.read(profilesProvider.notifier);
      n.update(c.read(currentProfileProvider).copyWith(name: 'Trevor'));
      n.add('Sam', palette: 2);
      final kids = n.add('Kids', palette: 3)!;
      n.update(kids.copyWith(pin: '1234'));
      n.add('Guest', palette: 5);
      appRouter.go('/home');
      await shot(tester, '$label-home-profile-chip');

      c.read(profileGateProvider.notifier).open();
      await shot(tester, '$label-whos-watching');
      await tester.tap(find.text('Kids'));
      await app.settle(tester);
      await tester.tap(find.text('1').last);
      await tester.tap(find.text('2').last);
      await shot(tester, '$label-pin');
      c.read(profileGateProvider.notifier).close();
      await app.settle(tester);

      if (label == 'desktop') {
        await tester.tap(find.text('T').first);
      } else {
        await tester.longPress(find.text('Settings').last);
      }
      await shot(tester, '$label-profile-switcher');
      await tester.tap(find.text('Manage profiles'));
      await shot(tester, '$label-manage-profiles');
      await tester.tap(find.text('Sam'));
      await shot(tester, '$label-edit-profile');

      await tester.pumpWidget(const SizedBox());
      await app.settle(tester);
    });
  }
}
