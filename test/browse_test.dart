import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cinevora/core/settings.dart';
import 'package:cinevora/features/discover/discover_page.dart';
import 'package:cinevora/features/library/library_store.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cinevora/metadata/metadata_provider.dart';
import 'package:cinevora/metadata/metadata_repository.dart';
import 'package:cinevora/metadata/models.dart';

import 'app_test.dart' show FakeMetadata;

/// Fake source that counts catalog calls and can fail on demand.
class _Counting extends FakeMetadata {
  int calls = 0;
  bool failPages = false;
  int perPage = 12;

  @override
  Future<List<MediaItem>> catalog(
    MediaType type,
    CatalogKind kind, {
    int page = 1,
  }) async {
    calls++;
    if (failPages && page > 1) throw Exception('offline');
    return [
      for (var i = 0; i < perPage; i++) FakeMetadata.item(i + page * 100, type),
    ];
  }
}

void main() {
  test('a failed page is not retried until Try again', () async {
    final src = _Counting();
    final c = BrowseController(() => src);
    c.reset();
    await Future<void>.delayed(Duration.zero);
    expect(c.items, hasLength(12));

    src.failPages = true;
    await c.loadMore();
    expect(c.error, isNotNull);
    expect(src.calls, 2);

    // Scrolling calls loadMore again and again: it must stay quiet.
    await c.loadMore();
    await c.loadMore();
    expect(src.calls, 2);
    expect(c.canLoadMore, isFalse);

    src.failPages = false;
    c.retry();
    await Future<void>.delayed(Duration.zero);
    expect(src.calls, 3);
    expect(c.error, isNull);
    expect(c.items, hasLength(24));
  });

  test('leaving mid-load does not notify a disposed controller', () async {
    final src = _Counting();
    final c = BrowseController(() => src);
    c.reset();
    c.dispose();
    // Would throw "used after being disposed" before the fix.
    await Future<void>.delayed(Duration.zero);
    c.reset();
    c.retry();
  });

  Future<_Counting> pumpDiscover(
    WidgetTester tester, {
    bool failPages = false,
  }) async {
    tester.view.physicalSize = const Size(2400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = await databaseFactoryMemory.openDatabase(
      'browse-${DateTime.now().microsecondsSinceEpoch}',
    );
    final src = _Counting()
      ..perPage = 4
      ..failPages = failPages;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          databaseProvider.overrideWithValue(db),
          metadataProvider.overrideWithValue(src),
        ],
        child: const MaterialApp(home: Scaffold(body: DiscoverPage())),
      ),
    );
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    return src;
  }

  testWidgets('a short first page on a big window loads the next one', (
    tester,
  ) async {
    final src = await pumpDiscover(tester);
    // Four posters can't fill a 1600px tall window, so more pages load
    // without any scrolling.
    expect(src.calls, greaterThan(1));
  });

  testWidgets('a failed next page shows a retry footer', (tester) async {
    final src = await pumpDiscover(tester, failPages: true);
    expect(find.text("Couldn't load more titles."), findsOneWidget);
    expect(src.calls, 2);

    src.failPages = false;
    await tester.tap(find.text('Try again'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text("Couldn't load more titles."), findsNothing);
    expect(src.calls, greaterThan(2));
    // Let staggered entrance animations of the new posters finish.
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  });

  testWidgets('Movies / Series toggle is announced and keyboard operable', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    var picked = MediaType.movie;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: StatefulBuilder(
              builder: (context, setState) => TypeToggle(
                value: picked,
                onChanged: (t) => setState(() => picked = t),
              ),
            ),
          ),
        ),
      ),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('Movies')),
      matchesSemantics(
        label: 'Movies',
        isButton: true,
        hasSelectedState: true,
        isSelected: true,
        isInMutuallyExclusiveGroup: true,
        isFocusable: true,
        hasEnabledState: false,
        hasTapAction: true,
        hasFocusAction: true,
      ),
    );

    // Tab to Movies, then Series, and activate it with Enter.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump(const Duration(milliseconds: 400));
    expect(picked, MediaType.series);
    handle.dispose();
  });
}
