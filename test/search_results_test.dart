import 'dart:async';

import 'package:cinevora/core/settings.dart';
import 'package:cinevora/features/library/library_store.dart';
import 'package:cinevora/features/search/search_page.dart';
import 'package:cinevora/metadata/metadata_repository.dart';
import 'package:cinevora/metadata/models.dart';
import 'package:cinevora/widgets/media_cards.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_test.dart' show FakeMetadata, settle;

late SharedPreferences _prefs;

Future<void> _pump(
  WidgetTester tester,
  Future<List<MediaItem>> Function(String) search,
) async {
  tester.view.physicalSize = const Size(1200, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  NetImage.debugBuilder = (_, _) => const SizedBox();
  addTearDown(() => NetImage.debugBuilder = null);
  SharedPreferences.setMockInitialValues({'reduceMotion': true});
  _prefs = await SharedPreferences.getInstance();
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => const Scaffold(body: SearchPage()),
      ),
      GoRoute(path: '/title/:t/:id', builder: (_, _) => const Text('opened')),
      GoRoute(path: '/genre/:t/:g', builder: (_, _) => const Text('genre')),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(_prefs),
        metadataProvider.overrideWithValue(FakeMetadata()),
        libraryProvider.overrideWithValue(const AsyncData([])),
        searchProvider.overrideWith((ref, q) => search(q)),
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await settle(tester);
}

Future<void> _type(WidgetTester tester, String q) async {
  await tester.enterText(find.byType(TextField), q);
  await settle(tester);
}

void main() {
  final movie = FakeMetadata.item(1, MediaType.movie);

  testWidgets('results stay up while the next query loads', (tester) async {
    final slow = Completer<List<MediaItem>>();
    await _pump(tester, (q) => q == 'du' ? Future.value([movie]) : slow.future);
    await _type(tester, 'du');
    expect(find.byType(PosterCard), findsOneWidget);
    await _type(tester, 'dune');
    expect(find.byType(PosterCard), findsOneWidget);
    slow.complete(const []);
    await settle(tester);
    expect(find.byType(PosterCard), findsNothing);
    expect(find.textContaining('Nothing found'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
  });

  testWidgets('a type filter hiding every match says so', (tester) async {
    await _pump(tester, (_) async => [movie]);
    await tester.tap(find.text('Series'));
    await _type(tester, 'dune');
    expect(find.text('No series match "dune".'), findsOneWidget);
    await tester.tap(find.text('Show all results'));
    await settle(tester);
    expect(find.byType(PosterCard), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
  });

  testWidgets('opening a result remembers the search', (tester) async {
    await _pump(tester, (_) async => [movie]);
    await _type(tester, 'dune');
    expect(_prefs.getStringList('recentSearches'), isNull);
    await tester.tap(find.byType(PosterCard));
    await settle(tester);
    expect(find.text('opened'), findsOneWidget);
    expect(_prefs.getStringList('recentSearches'), ['dune']);
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
  });

  testWidgets('genre tiles open from the keyboard', (tester) async {
    await _pump(tester, (_) async => const []);
    final tile = find.byType(GenreTile).first;
    Focus.of(
      tester.element(
        find.descendant(of: tile, matching: find.byType(GestureDetector)),
      ),
    ).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);
    expect(find.text('genre'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
  });
}
