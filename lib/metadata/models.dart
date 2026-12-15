/// Provider-neutral metadata models shared by TMDB and Cinemeta.
library;

enum MediaType {
  movie,
  series;

  String get label => this == movie ? 'Movie' : 'Series';

  /// Path segment used by Stremio addons and our router.
  String get stremio => this == movie ? 'movie' : 'series';

  /// Path segment used by TMDB.
  String get tmdb => this == movie ? 'movie' : 'tv';

  static MediaType parse(String s) =>
      (s == 'series' || s == 'tv') ? MediaType.series : MediaType.movie;
}

/// A movie or show as it appears in rows, grids and the library.
///
/// [id] is the provider-specific id used for routing: `tmdb:<n>` for TMDB
/// items and `tt...` for Cinemeta items. [imdbId] is the common key that
/// stream sources (TorBox, Stremio addons) use.
class MediaItem {
  const MediaItem({
    required this.id,
    required this.type,
    required this.title,
    this.imdbId,
    this.overview,
    this.posterUrl,
    this.backdropUrl,
    this.logoUrl,
    this.year,
    this.rating,
    this.genres = const [],
  });

  final String id;
  final MediaType type;
  final String title;
  final String? imdbId;
  final String? overview;
  final String? posterUrl;
  final String? backdropUrl;
  final String? logoUrl;
  final int? year;
  final double? rating;
  final List<String> genres;

  String get key => '${type.stremio}/$id';

  Map<String, dynamic> toJson() => {
    'id': id,
    'type': type.stremio,
    'title': title,
    'imdbId': imdbId,
    'overview': overview,
    'posterUrl': posterUrl,
    'backdropUrl': backdropUrl,
    'logoUrl': logoUrl,
    'year': year,
    'rating': rating,
    'genres': genres,
  };

  factory MediaItem.fromJson(Map<String, dynamic> j) => MediaItem(
    id: j['id'] as String,
    type: MediaType.parse(j['type'] as String),
    title: j['title'] as String,
    imdbId: j['imdbId'] as String?,
    overview: j['overview'] as String?,
    posterUrl: j['posterUrl'] as String?,
    backdropUrl: j['backdropUrl'] as String?,
    logoUrl: j['logoUrl'] as String?,
    year: j['year'] as int?,
    rating: (j['rating'] as num?)?.toDouble(),
    genres: (j['genres'] as List?)?.cast<String>() ?? const [],
  );

  @override
  bool operator ==(Object other) => other is MediaItem && other.key == key;

  @override
  int get hashCode => key.hashCode;
}

class CastMember {
  const CastMember({
    required this.name,
    this.id,
    this.character,
    this.photoUrl,
  });

  /// `tmdb:<n>` when the person can be opened, otherwise null.
  final String? id;
  final String name;
  final String? character;
  final String? photoUrl;
}

class Episode {
  const Episode({
    required this.season,
    required this.episode,
    required this.title,
    this.overview,
    this.stillUrl,
    this.airDate,
    this.runtime,
    this.rating,
  });

  final int season;
  final int episode;
  final String title;
  final String? overview;
  final String? stillUrl;
  final DateTime? airDate;
  final int? runtime;
  final double? rating;

  String get code =>
      'S${season.toString().padLeft(2, '0')}E${episode.toString().padLeft(2, '0')}';

  /// Whether this episode comes after [other] in watch order.
  bool isAfter(Episode other) =>
      season != other.season ? season > other.season : episode > other.episode;

  Map<String, dynamic> toJson() => {
    'season': season,
    'episode': episode,
    'title': title,
    'overview': overview,
    'stillUrl': stillUrl,
    'airDate': airDate?.toIso8601String(),
    'runtime': runtime,
  };

  factory Episode.fromJson(Map<String, dynamic> j) => Episode(
    season: j['season'] as int,
    episode: j['episode'] as int,
    title: j['title'] as String? ?? 'Episode ${j['episode']}',
    overview: j['overview'] as String?,
    stillUrl: j['stillUrl'] as String?,
    airDate: DateTime.tryParse(j['airDate'] as String? ?? ''),
    runtime: j['runtime'] as int?,
  );
}

class SeasonSummary {
  const SeasonSummary({
    required this.number,
    required this.name,
    this.episodeCount,
    this.posterUrl,
  });

  final int number;
  final String name;
  final int? episodeCount;
  final String? posterUrl;
}

class MediaDetails {
  const MediaDetails({
    required this.item,
    this.tagline,
    this.runtime,
    this.releaseDate,
    this.status,
    this.cast = const [],
    this.directors = const [],
    this.trailerYoutubeKeys = const [],
    this.seasons = const [],
    this.episodes = const [],
    this.recommendations = const [],
    this.franchise,
    this.lastAired,
    this.nextAired,
  });

  final MediaItem item;
  final String? tagline;
  final int? runtime;
  final String? releaseDate;
  final String? status;
  final List<CastMember> cast;
  final List<String> directors;
  final List<String> trailerYoutubeKeys;
  final List<SeasonSummary> seasons;

  /// Pre-loaded episodes (Cinemeta returns all of them with the meta).
  /// TMDB loads them per season instead.
  final List<Episode> episodes;
  final List<MediaItem> recommendations;

  /// What ties this title to a franchise (TMDB only), resolved lazily into
  /// a "More from this franchise" row.
  final FranchiseRef? franchise;

  /// Series only: the newest episode that has aired, and the next one
  /// scheduled (TMDB's last/next_episode_to_air; derived from the episode
  /// list for Cinemeta). Used for new-episode tracking.
  final Episode? lastAired;
  final Episode? nextAired;
}

/// The newest aired and next upcoming episode in [episodes], by air date
/// relative to [now]. Episodes without a date are ignored.
({Episode? last, Episode? next}) airedBounds(
  List<Episode> episodes,
  DateTime now,
) {
  Episode? last;
  Episode? next;
  for (final e in episodes) {
    final d = e.airDate;
    if (d == null) continue;
    if (!d.isAfter(now)) {
      if (last == null || e.isAfter(last)) last = e;
    } else if (next == null || next.isAfter(e)) {
      next = e;
    }
  }
  return (last: last, next: next);
}

/// Pointers to the franchise a title belongs to: its TMDB collection
/// (e.g. "Harry Potter Collection") and/or a wider shared universe found
/// through a franchise keyword or studio (e.g. the MCU).
class FranchiseRef {
  const FranchiseRef({
    this.collectionId,
    this.collectionName,
    this.universeName,
    this.keywordId,
    this.companyId,
  });

  final int? collectionId;
  final String? collectionName;
  final String? universeName;
  final int? keywordId;
  final int? companyId;

  bool get hasUniverse => keywordId != null || companyId != null;

  /// Display name: the universe if there is one, else the collection
  /// without TMDB's " Collection" suffix.
  String get name =>
      universeName ??
      (collectionName ?? 'this franchise').replaceFirst(
        RegExp(r'\s+(Collection|Saga|Series)$', caseSensitive: false),
        '',
      );
}

/// The resolved franchise row.
class Franchise {
  const Franchise({required this.name, required this.items});
  final String name;
  final List<MediaItem> items;
}

class Person {
  const Person({
    required this.id,
    required this.name,
    this.biography,
    this.photoUrl,
    this.birthday,
    this.placeOfBirth,
    this.knownFor,
    this.credits = const [],
  });

  final String id;
  final String name;
  final String? biography;
  final String? photoUrl;
  final String? birthday;
  final String? placeOfBirth;
  final String? knownFor;
  final List<MediaItem> credits;
}

class Genre {
  const Genre(this.id, this.name);

  /// TMDB numeric id as a string, or the genre name for Cinemeta.
  final String id;
  final String name;
}

/// A named list of items for a row on the home page.
class Catalog {
  const Catalog(this.title, this.items);
  final String title;
  final List<MediaItem> items;
}
