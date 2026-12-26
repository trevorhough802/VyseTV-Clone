import 'package:cinevora/features/history/continue_watching_row.dart';
import 'package:cinevora/features/history/history_store.dart';
import 'package:cinevora/features/person/person_page.dart';
import 'package:cinevora/metadata/models.dart';
import 'package:cinevora/widgets/media_cards.dart';
import 'package:cinevora/widgets/rail.dart';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _host(Widget child) => ProviderScope(
  child: MaterialApp(home: Scaffold(body: child)),
);

void main() {
  setUp(
    () =>
        NetImage.debugBuilder = (_, _) => const ColoredBox(color: Colors.grey),
  );
  tearDown(() => NetImage.debugBuilder = null);

  group('person page', () {
    test('facts line skips missing and blank parts', () {
      expect(personFacts(const Person(id: '1', name: 'A')), isEmpty);
      expect(
        personFacts(
          const Person(
            id: '1',
            name: 'A',
            knownFor: 'Acting',
            birthday: ' ',
            placeOfBirth: 'London',
          ),
        ),
        'Acting  •  London',
      );
      expect(
        personFacts(const Person(id: '1', name: 'A', birthday: '1970-01-01')),
        'Born Jan 1, 1970',
      );
    });

    testWidgets('short bios have no Read more button', (tester) async {
      await tester.pumpWidget(
        _host(const SizedBox(width: 600, child: PersonBio(text: 'Short.'))),
      );
      expect(find.text('Read more'), findsNothing);
    });

    testWidgets('long bios expand and collapse', (tester) async {
      await tester.pumpWidget(
        _host(
          SingleChildScrollView(
            child: SizedBox(
              width: 400,
              child: PersonBio(text: List.filled(80, 'Lorem ipsum').join(' ')),
            ),
          ),
        ),
      );
      expect(find.text('Read more'), findsOneWidget);
      await tester.tap(find.text('Read more'));
      await tester.pumpAndSettle();
      expect(find.text('Show less'), findsOneWidget);
    });
  });

  group('rail', () {
    testWidgets('title is a header and hidden chevrons are not announced', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        _host(
          Rail(
            title: 'Trending',
            height: 100,
            itemCount: 30,
            itemBuilder: (_, i) => SizedBox(width: 120, child: Text('$i')),
          ),
        ),
      );
      await tester.pump();
      expect(
        tester.getSemantics(find.text('Trending')),
        matchesSemantics(label: 'Trending', isHeader: true),
      );
      expect(find.bySemanticsLabel('Scroll forward'), findsNothing);
      expect(find.bySemanticsLabel('Scroll back'), findsNothing);
      handle.dispose();
    });
  });

  group('continue watching card', () {
    final progress = WatchProgress(
      item: const MediaItem(
        id: 'tt1',
        type: MediaType.series,
        title: 'Severance',
        backdropUrl: 'https://example.com/b.jpg',
      ),
      season: 2,
      episode: 3,
      position: const Duration(minutes: 10),
      duration: const Duration(minutes: 50),
      updatedAt: DateTime(2026),
    );

    testWidgets('is one button with title and progress for screen readers', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        _host(Center(child: ResumeCard(progress: progress, width: 340))),
      );
      final node = tester.getSemantics(
        find.bySemanticsLabel(RegExp('^Severance')),
      );
      final data = node.getSemanticsData();
      expect(data.label, 'Severance, S2 E3  ·  40 min left');
      expect(data.flagsCollection.isButton, isTrue);
      expect(data.customSemanticsActionIds, hasLength(2));
      handle.dispose();
    });

    testWidgets('menu key opens the card menu', (tester) async {
      await tester.pumpWidget(
        _host(Center(child: ResumeCard(progress: progress, width: 340))),
      );
      // Focus the card with the keyboard.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
      await tester.pumpAndSettle();
      expect(find.text('Remove from Continue watching'), findsOneWidget);
    });
  });
}
