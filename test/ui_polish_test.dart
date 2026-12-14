import 'package:cinevora/core/router.dart';
import 'package:cinevora/core/settings.dart';
import 'package:cinevora/features/home/hero_carousel.dart';
import 'package:cinevora/features/library/library_store.dart';
import 'package:cinevora/metadata/models.dart';
import 'package:cinevora/widgets/effects.dart';
import 'package:cinevora/widgets/media_cards.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_test.dart' show FakeMetadata, pumpApp, settle;

void main() {
  test('image decode sizes snap to shared buckets', () {
    expect(NetImage.decodeBucket(0), 1);
    expect(NetImage.decodeBucket(1), 64);
    expect(NetImage.decodeBucket(240), 256);
    expect(NetImage.decodeBucket(250), 256);
    expect(NetImage.decodeBucket(256), 256);
    expect(NetImage.decodeBucket(600), 640);
    expect(NetImage.decodeBucket(1281), 1536);
    // Neighbouring sizes (a window being resized) share one decode.
    final sizes = {for (var w = 1300.0; w < 1500; w += 7) w};
    expect(sizes.map(NetImage.decodeBucket).toSet(), hasLength(1));
  });

  testWidgets('icon-only glass buttons are named for screen readers', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: GlassButton(
            icon: Icons.arrow_back_rounded,
            tooltip: 'Back',
            onPressed: () => taps++,
          ),
        ),
      ),
    );
    expect(find.bySemanticsLabel('Back'), findsOneWidget);
    expect(
      find.byWidgetPredicate((w) => w is Tooltip && w.message == 'Back'),
      findsOneWidget,
    );
    await tester.tap(find.byType(GlassButton));
    expect(taps, 1);
    handle.dispose();
  });

  testWidgets('recent searches can be removed one by one or cleared', (
    tester,
  ) async {
    await pumpApp(tester, const Size(1600, 1000));
    appRouter.go('/search');
    await settle(tester);

    final field = find.byType(TextField).first;
    for (final q in ['dune', 'alien']) {
      await tester.enterText(field, q);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await settle(tester);
    }
    await tester.enterText(field, '');
    await settle(tester);

    expect(find.text('Recent'), findsOneWidget);
    expect(find.widgetWithText(InputChip, 'dune'), findsOneWidget);
    expect(find.widgetWithText(InputChip, 'alien'), findsOneWidget);

    await tester.tap(find.byTooltip('Remove "dune"'));
    await settle(tester);
    expect(find.widgetWithText(InputChip, 'dune'), findsNothing);
    expect(find.widgetWithText(InputChip, 'alien'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, 'Clear'));
    await settle(tester);
    expect(find.text('Recent'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await settle(tester);
  });

  testWidgets('hero survives a refresh that returns fewer titles', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({'autoplayTrailers': false});
    final prefs = await SharedPreferences.getInstance();
    final db = await databaseFactoryMemory.openDatabase('hero-refresh');

    List<MediaDetails> details(int n) => [
      for (var i = 0; i < n; i++)
        MediaDetails(item: FakeMetadata.item(i, MediaType.movie)),
    ];
    final items = ValueNotifier(details(5));
    final shown = <String>[];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          databaseProvider.overrideWithValue(db),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder(
              valueListenable: items,
              builder: (_, list, _) => HeroCarousel(
                items: list,
                height: 700,
                onChanged: (d) => shown.add(d.item.id),
              ),
            ),
          ),
        ),
      ),
    );
    // Let the carousel move on to the fourth slide (9 s per slide).
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(seconds: 9));
      await tester.pump(const Duration(milliseconds: 600));
    }
    expect(shown.last, 'tt3');

    // A refresh returns only two titles: no RangeError, back to the first.
    items.value = details(2);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.takeException(), isNull);
    expect(shown.last, 'tt0');

    // A refresh that still features the current title stays on it.
    items.value = details(2).reversed.toList();
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Movie number 0'), findsWidgets);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
