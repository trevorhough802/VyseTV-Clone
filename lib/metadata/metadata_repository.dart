import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/settings.dart';
import 'cinemeta_client.dart';
import 'metadata_provider.dart';
import 'models.dart';
import 'tmdb_client.dart';

/// TMDB when a key is set, Cinemeta otherwise.
final metadataProvider = Provider<MetadataProvider>((ref) {
  final key = ref.watch(settingsProvider.select((s) => s.tmdbKey));
  if (key.trim().isNotEmpty) return TmdbClient(key);
  return CinemetaClient();
});

typedef CatalogArgs = ({MediaType type, CatalogKind kind, int page});

final catalogProvider = FutureProvider.family<List<MediaItem>, CatalogArgs>((
  ref,
  a,
) {
  return ref.watch(metadataProvider).catalog(a.type, a.kind, page: a.page);
});

final genresProvider = FutureProvider.family<List<Genre>, MediaType>((
  ref,
  type,
) {
  return ref.watch(metadataProvider).genres(type);
});

typedef GenreArgs = ({
  MediaType type,
  String genreId,
  String genreName,
  int page,
});

final genreCatalogProvider = FutureProvider.family<List<MediaItem>, GenreArgs>((
  ref,
  a,
) {
  return ref
      .watch(metadataProvider)
      .byGenre(a.type, Genre(a.genreId, a.genreName), page: a.page);
});

final searchProvider = FutureProvider.autoDispose
    .family<List<MediaItem>, String>((ref, q) {
      return ref.watch(metadataProvider).search(q);
    });

typedef DetailsArgs = ({MediaType type, String id});

/// Details are opened by id. A Cinemeta id (`tt...`) opened while TMDB is
/// active is translated through TMDB's /find so the library keeps working
/// after the user adds a key.
final detailsProvider = FutureProvider.family<MediaDetails, DetailsArgs>((
  ref,
  a,
) async {
  final p = ref.watch(metadataProvider);
  if (p is TmdbClient && !a.id.startsWith('tmdb:')) {
    final found = await p.findByImdb(a.id);
    if (found != null) return p.details(found.type, found.id);
  }
  if (p is CinemetaClient && !a.id.startsWith('tt')) {
    throw StateError(
      'This title was saved from TMDB. Add a TMDB key in Settings to open it.',
    );
  }
  return p.details(a.type, a.id);
});

typedef SeasonArgs = ({String id, int season});

final seasonProvider = FutureProvider.family<List<Episode>, SeasonArgs>((
  ref,
  a,
) {
  return ref.watch(metadataProvider).season(a.id, a.season);
});

final personProvider = FutureProvider.family<Person, String>((ref, id) {
  return ref.watch(metadataProvider).person(id);
});

/// Items for the home hero: trending movies and shows that have backdrops,
/// with details loaded so we have logos and trailer keys.
final heroItemsProvider = FutureProvider<List<MediaDetails>>((ref) async {
  final p = ref.watch(metadataProvider);
  final lists = await Future.wait([
    p.catalog(MediaType.movie, CatalogKind.trending),
    p.catalog(MediaType.series, CatalogKind.trending),
  ]);
  final picks = <MediaItem>[];
  for (var i = 0; picks.length < 6 && i < 20; i++) {
    for (final l in lists) {
      if (i < l.length && l[i].backdropUrl != null && picks.length < 6) {
        picks.add(l[i]);
      }
    }
  }
  final details = await Future.wait(
    picks.map(
      (i) => p
          .details(i.type, i.id)
          .then<MediaDetails?>((d) => d)
          .catchError((_) => null),
    ),
  );
  return details.whereType<MediaDetails>().toList();
});
