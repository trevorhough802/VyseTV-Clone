// ignore_for_file: invalid_use_of_visible_for_testing_member
// Renders the viewer profile screens ("Who's watching?", Manage profiles,
// the editor and the toolbar switcher) to PNGs for design review (not part
// of CI).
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
  final text = [
    for (final f in fonts)
      if (!f.path.contains('Display')) f.path,
  ];
  await load('Inter', text);
  await load('Roboto', text);
  await load('InterDisplay', [
    for (final f in fonts)
      if (f.path.contains('Display')) f.path,
  ]);
}

final _cache = <String, ui.Image>{};

ui.Image _art(String url) => _cache.putIfAbsent(url, () {
  final hue = (url.hashCode % 360).toDouble();
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  const r = Rect.fromLTWH(0, 0, 640, 480);
  c.drawRect(
    r,
    Paint()
      ..shader = ui.Gradient.linear(r.topLeft, r.bottomRight, [
        HSLColor.fromAHSL(1, hue, 0.45, 0.32).toColor(),
        HSLColor.fromAHSL(1, (hue + 50) % 360, 0.55, 0.12).toColor(),
      ]),
  );
  return rec.endRecording().toImageSync(640, 480);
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
        tester.element(find.byType(Scaffold).first),
      );
      final n = c.read(profilesProvider.notifier);
      n.update(c.read(currentProfileProvider).copyWith(name: 'Trevor'));
      n.add('Alex', color: 1);
      n.add('Kids', color: 2, pin: '1234');
      n.add('Guest', color: 3);

      if (label == 'desktop') {
        appRouter.go('/home');
        await shot(tester, '$label-toolbar-profile');
      }

      appRouter.push('/profiles');
      await shot(tester, '$label-profiles');

      await tester.tap(find.text('Manage profiles'));
      await shot(tester, '$label-profiles-manage');

      await tester.tap(find.text('Alex'));
      await shot(tester, '$label-profiles-edit');
    });

    testWidgets('$label settings profiles and library filter', (tester) async {
      await app.pumpApp(tester, size);
      final c = ProviderScope.containerOf(
        tester.element(find.byType(Scaffold).first),
      );
      final n = c.read(profilesProvider.notifier);
      n.update(c.read(currentProfileProvider).copyWith(name: 'Trevor'));
      n.add('Alex', color: 1);
      n.add('Kids', color: 2, pin: '1234');

      appRouter.go('/settings');
      await app.settle(tester);
      await tester.tap(find.text('Profiles').first);
      await shot(tester, '$label-settings-profiles');
    });
  }
}
