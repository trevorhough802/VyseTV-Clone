import 'package:material_ui/material_ui.dart' show IconData, Icons;

import 'models.dart';

/// The home-page and discover catalogs every provider can serve.
enum CatalogKind { trending, popular, topRated, newReleases }

/// Sort orders offered on every browsable list.
enum SortMode {
  popular('Most popular', Icons.local_fire_department_rounded),
  rating('Highest rated', Icons.star_rounded),
  newest('Newest', Icons.new_releases_rounded),
  oldest('Oldest', Icons.history_rounded),
  title('Title A–Z', Icons.sort_by_alpha_rounded);

  const SortMode(this.label, this.icon);
  final String label;
  final IconData icon;

  /// Client-side ordering for lists the server can't sort.
  List<MediaItem> apply(List<MediaItem> items) {
    final out = [...items];
    switch (this) {
      case SortMode.popular:
        break; // provider order is popularity
      case SortMode.rating:
        out.sort((a, b) => (b.rating ?? 0).compareTo(a.rating ?? 0));
      case SortMode.newest:
        out.sort((a, b) => (b.year ?? 0).compareTo(a.year ?? 0));
      case SortMode.oldest:
        out.sort((a, b) => (a.year ?? 9999).compareTo(b.year ?? 9999));
      case SortMode.title:
        out.sort(compareTitles);
    }
    return out;
  }
}

final _leadingArticle = RegExp(r'^(the|a|an)\s+', caseSensitive: false);
final _leadingPunctuation = RegExp(r'^[^\p{L}\p{N}]+', unicode: true);

/// How a title files in an A–Z list, like a library shelf: case is
/// ignored, and a leading "The", "A" or "An" and leading punctuation
/// don't count ("The Batman" files under B, "'71" under 7).
String titleSortKey(String title) {
  var t = title.trim().replaceFirst(_leadingPunctuation, '');
  final rest = t.replaceFirst(_leadingArticle, '');
  // Keep titles that are only an article ("A") as they are.
  if (rest.isNotEmpty) t = rest;
  return t.toLowerCase();
}

/// A–Z comparison for [MediaItem]s using [titleSortKey], then year.
int compareTitles(MediaItem a, MediaItem b) {
  final c = titleSortKey(a.title).compareTo(titleSortKey(b.title));
  return c != 0 ? c : (a.year ?? 0).compareTo(b.year ?? 0);
}

/// Common interface over TMDB and Cinemeta so the UI never cares which one
/// is active.
abstract class MetadataProvider {
  String get name;

  /// Whether person pages (filmography) are available.
  bool get supportsPeople;

  Future<List<MediaItem>> catalog(
    MediaType type,
    CatalogKind kind, {
    int page = 1,
  });

  Future<List<Genre>> genres(MediaType type);

  /// Items in a genre. Providers sort server-side where they can.
  Future<List<MediaItem>> byGenre(
    MediaType type,
    Genre genre, {
    int page = 1,
    SortMode sort = SortMode.popular,
  });

  Future<List<MediaItem>> search(String query);

  Future<MediaDetails> details(MediaType type, String id);

  Future<List<Episode>> season(String id, int season);

  Future<Person> person(String id);
}
