import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/diagnostics.dart';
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
  SortMode sort,
});

final genreCatalogProvider = FutureProvider.family<List<MediaItem>, GenreArgs>((
  ref,
  a,
) {
  return ref
      .watch(metadataProvider)
      .byGenre(
        a.type,
        Genre(a.genreId, a.genreName),
        page: a.page,
        sort: a.sort,
      );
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
    final found = a.id.startsWith('tt') ? await p.findByImdb(a.id) : null;
    if (found != null) return p.details(found.type, found.id);
    throw StateError(
      'TMDB doesn\'t list this title. Switch the catalog to Cinemeta in '
      'Settings to open it.',
    );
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
  // A failing list (one endpoint down or timing out) still leaves a hero
  // made of the other kind; only when both fail does the hero error.
  Object? firstError;
  StackTrace? firstStack;
  Future<List<MediaItem>> trending(MediaType t) =>
      p.catalog(t, CatalogKind.trending).catchError((Object e, StackTrace st) {
        firstError ??= e;
        firstStack ??= st;
        diag.warn('Hero', 'Trending ${t.name} failed: $e');
        return <MediaItem>[];
      });
  final lists = await Future.wait([
    trending(MediaType.movie),
    trending(MediaType.series),
  ]);
  if (lists.every((l) => l.isEmpty) && firstError != null) {
    Error.throwWithStackTrace(firstError!, firstStack!);
  }
  final picks = <MediaItem>[];
  for (var i = 0; picks.length < 8 && i < 20; i++) {
    for (final l in lists) {
      if (i < l.length && l[i].backdropUrl != null && picks.length < 8) {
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

typedef GenreLookup = ({MediaType type, String name});

/// Finds the provider's genre for a name shown on a title, bridging naming
/// differences between TMDB movie/TV lists and Cinemeta.
final genreByNameProvider = FutureProvider.family<Genre, GenreLookup>((
  ref,
  a,
) async {
  final list = await ref.watch(genresProvider(a.type).future);
  String norm(String s) => s.toLowerCase().replaceAll(RegExp('[^a-z]'), '');
  const aliases = {
    'scifi': ['sciencefiction', 'scififantasy'],
    'sciencefiction': ['scifi', 'scififantasy'],
    'scififantasy': ['sciencefiction', 'scifi'],
    'action': ['actionadventure'],
    'adventure': ['actionadventure'],
    'actionadventure': ['action', 'adventure'],
    'war': ['warpolitics'],
    'warpolitics': ['war'],
    'fantasy': ['scififantasy'],
  };
  final want = norm(a.name);
  for (final key in [want, ...?aliases[want]]) {
    for (final g in list) {
      if (norm(g.name) == key) return g;
    }
  }
  return Genre(a.name, a.name);
});

/// "More from this franchise" for a title. With TMDB: the collection and
/// shared universe (MCU and friends). Otherwise, or when TMDB knows of
/// none: titles that share the franchise's name ("Iron Man" → "Iron Man 2",
/// "Star Trek: Discovery" → "Star Trek: Picard"). Null when there's none.
final franchiseProvider = FutureProvider.family<Franchise?, MediaDetails>((
  ref,
  d,
) async {
  final f = d.franchise;
  final p = ref.watch(metadataProvider);
  final title = d.item.title;
  Franchise? out;
  if (f != null && p is TmdbClient) {
    try {
      out = await p.franchise(f, self: d.item.key);
    } catch (e) {
      diag.warn('Franchise', '"$title": TMDB lookup failed: $e');
    }
  }
  if (out == null) {
    try {
      out = await franchiseByName(p, d.item);
    } catch (e) {
      diag.warn('Franchise', '"$title": name search failed: $e');
    }
  }
  diag.log(
    'Franchise',
    out == null
        ? '"$title": no franchise (${f == null ? 'no TMDB collection or universe' : 'TMDB returned nothing'}, no name matches)'
        : '"$title": ${out.name}, ${out.items.length} titles',
  );
  return out;
});

/// The franchise part of a title, when the title says it has one:
/// "Harry Potter and the Goblet of Fire" → "Harry Potter",
/// "Transformers: Dark of the Moon" → "Transformers", "Iron Man 3" →
/// "Iron Man". Null for titles with no such marker.
String? franchiseStem(String title) {
  final t = title.trim();
  final cut = RegExp(
    r'(:| - | – | and the | Part [0-9IVX]+\b| Chapter [0-9IVX]+\b)',
    caseSensitive: false,
  ).firstMatch(t);
  if (cut != null && cut.start >= 3) return t.substring(0, cut.start).trim();
  final numbered = RegExp(r'^(.{3,}?)\s+(\d{1,2}|[IVX]{1,4})$').firstMatch(t);
  if (numbered != null) return numbered.group(1)!.trim();
  return null;
}

/// Whether [candidate] is an entry of the franchise named [stem].
bool isFranchiseEntry(String stem, String candidate) {
  final s = stem.toLowerCase();
  final c = candidate.toLowerCase().trim();
  if (c == s) return true;
  if (!c.startsWith(s)) return false;
  return RegExp(
    r'^(:| - | – | and the | part [0-9ivx]+\b| chapter [0-9ivx]+\b|\s+(\d{1,2}|[ivx]{1,4})\b)',
  ).hasMatch(c.substring(s.length));
}

/// Name-based franchise lookup through any metadata provider.
Future<Franchise?> franchiseByName(MetadataProvider p, MediaItem item) async {
  final stem = franchiseStem(item.title) ?? item.title;
  if (stem.length < 3) return null;
  final results = await p.search(stem);
  final seen = <String>{item.key};
  final items = [
    for (final r in results)
      if (r.posterUrl != null &&
          isFranchiseEntry(stem, r.title) &&
          seen.add(r.key))
        r,
  ]..sort((a, b) => (a.year ?? 9999).compareTo(b.year ?? 9999));
  if (items.isEmpty) return null;
  return Franchise(name: stem, items: items);
}
