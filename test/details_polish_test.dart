import 'package:cinevora/features/details/season_pick.dart';
import 'package:cinevora/features/history/history_store.dart';
import 'package:cinevora/metadata/models.dart';
import 'package:cinevora/widgets/rail.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const show = MediaItem(id: 'tmdb:1', type: MediaType.series, title: 'Show');
const other = MediaItem(id: 'tmdb:2', type: MediaType.series, title: 'Other');

const details = MediaDetails(
  item: show,
  seasons: [
    SeasonSummary(number: 1, name: 'Season 1', episodeCount: 8),
    SeasonSummary(number: 2, name: 'Season 2', episodeCount: 10),
    SeasonSummary(number: 3, name: 'Season 3', episodeCount: 6),
  ],
);

WatchProgress progress(
  MediaItem item,
  int season,
  int episode, {
  double fraction = 0.5,
}) => WatchProgress(
  item: item,
  season: season,
  episode: episode,
  position: Duration(seconds: (fraction * 1000).round()),
  duration: const Duration(seconds: 1000),
  updatedAt: DateTime(2026),
);

void main() {
  group('initialSeason', () {
    test('first season for shows not started', () {
      expect(initialSeason(details, const []), 1);
      expect(initialSeason(details, [progress(other, 3, 1)]), 1);
    });

    test('season of the most recent episode watched', () {
      expect(
        initialSeason(details, [progress(show, 2, 4), progress(show, 1, 2)]),
        2,
      );
    });

    test('next season after finishing a season finale', () {
      expect(initialSeason(details, [progress(show, 2, 10, fraction: 1)]), 3);
      // Unfinished finale stays put.
      expect(initialSeason(details, [progress(show, 2, 10)]), 2);
      // Finishing the last season has nowhere to go.
      expect(initialSeason(details, [progress(show, 3, 6, fraction: 1)]), 3);
    });

    test('unknown seasons fall back to the first', () {
      expect(initialSeason(details, [progress(show, 0, 1)]), 1);
      expect(
        initialSeason(const MediaDetails(item: show), [progress(show, 2, 1)]),
        1,
      );
    });
  });

  group('resumeEpisodeIndex', () {
    final eps = [
      for (var i = 1; i <= 5; i++) Episode(season: 2, episode: i, title: 'E$i'),
    ];

    test('starts at the first episode when none were watched', () {
      expect(resumeEpisodeIndex(show, eps, const []), 0);
      expect(resumeEpisodeIndex(show, eps, [progress(show, 1, 3)]), 0);
    });

    test('lands on an unfinished episode', () {
      expect(resumeEpisodeIndex(show, eps, [progress(show, 2, 3)]), 2);
    });

    test('moves past a finished one, but not off the end', () {
      expect(
        resumeEpisodeIndex(show, eps, [progress(show, 2, 3, fraction: 1)]),
        3,
      );
      expect(
        resumeEpisodeIndex(show, eps, [progress(show, 2, 5, fraction: 1)]),
        4,
      );
    });
  });

  testWidgets('a rail start offset past the end is clamped', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Rail(
            height: 120,
            itemCount: 3,
            initialScrollOffset: 10000,
            itemBuilder: (_, i) => SizedBox(width: 100, child: Text('item $i')),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('item 0'), findsOneWidget);
  });
}
