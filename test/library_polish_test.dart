import 'package:cinevora/core/router.dart';
import 'package:cinevora/features/library/library_store.dart';
import 'package:cinevora/metadata/metadata_provider.dart';
import 'package:cinevora/metadata/models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'app_test.dart' show pumpApp, settle;

MediaItem _m(String title, {int? year}) =>
    MediaItem(id: title, type: MediaType.movie, title: title, year: year);

void main() {
  test('A–Z ignores leading articles, punctuation and case', () {
    expect(titleSortKey('The Batman'), 'batman');
    expect(titleSortKey('A Quiet Place'), 'quiet place');
    expect(titleSortKey('An Education'), 'education');
    expect(titleSortKey("'71"), '71');
    expect(titleSortKey('Theodore'), 'theodore');
    expect(titleSortKey('A'), 'a');

    final sorted = SortMode.title.apply([
      _m('The Batman'),
      _m('Zodiac'),
      _m('alien'),
      _m('A Quiet Place'),
      _m('Dune', year: 2021),
      _m('Dune', year: 1984),
    ]);
    expect(
      [for (final m in sorted) '${m.title}${m.year ?? ''}'],
      [
        'alien',
        'The Batman',
        'Dune1984',
        'Dune2021',
        'A Quiet Place',
        'Zodiac',
      ],
    );
  });

  testWidgets('an empty Series filter says so instead of "library is empty"', (
    tester,
  ) async {
    await pumpApp(
      tester,
      const Size(1600, 1000),
      overrides: [
        libraryProvider.overrideWithValue(
          AsyncData([LibraryEntry(_m('Alien', year: 1979), DateTime(2026))]),
        ),
      ],
    );
    appRouter.go('/library');
    await settle(tester);
    expect(find.text('1 saved title'), findsOneWidget);

    await tester.tap(find.text('Series'));
    await settle(tester);
    expect(find.textContaining('No series saved yet'), findsOneWidget);
    expect(find.textContaining('Your library is empty'), findsNothing);

    await tester.tap(find.text('Show all'));
    await settle(tester);
    expect(find.textContaining('No series saved yet'), findsNothing);
    expect(find.text('Alien'), findsWidgets);
  });
}
