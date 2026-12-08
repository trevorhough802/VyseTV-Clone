import 'models.dart';

/// The home-page and discover catalogs every provider can serve.
enum CatalogKind { trending, popular, topRated, newReleases }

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

  Future<List<MediaItem>> byGenre(MediaType type, Genre genre, {int page = 1});

  Future<List<MediaItem>> search(String query);

  Future<MediaDetails> details(MediaType type, String id);

  Future<List<Episode>> season(String id, int season);

  Future<Person> person(String id);
}
