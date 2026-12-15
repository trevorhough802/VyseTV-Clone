import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sembast/sembast_io.dart';

import '../../core/profiles.dart';
import '../../metadata/models.dart';
import '../../sync/simkl.dart';

/// Opens the local sembast database (library, later watch history).
Future<Database> openAppDatabase() async {
  final dir = await getApplicationSupportDirectory();
  return databaseFactoryIo.openDatabase(p.join(dir.path, 'cinevora.db'));
}

/// Overridden in main() with the opened database.
final databaseProvider = Provider<Database>(
  (ref) => throw UnimplementedError('databaseProvider not overridden'),
);

class LibraryEntry {
  const LibraryEntry(this.item, this.addedAt);
  final MediaItem item;
  final DateTime addedAt;
}

/// Saved movies and shows, keyed by [MediaItem.key].
class LibraryStore {
  LibraryStore(this._db, [String profileId = Profile.defaultId])
    : _store = stringMapStoreFactory.store(profileScoped('library', profileId));

  final Database _db;
  final StoreRef<String, Map<String, Object?>> _store;

  Stream<List<LibraryEntry>> watchAll() => _store
      .query(finder: Finder(sortOrders: [SortOrder('addedAt', false)]))
      .onSnapshots(_db)
      .map((snaps) => [for (final s in snaps) ?_parse(s.value)]);

  /// Skips a record that can't be read instead of failing the whole
  /// Library (and every "saved" badge) on one bad entry.
  static LibraryEntry? _parse(Map<String, Object?> v) {
    try {
      return LibraryEntry(
        MediaItem.fromJson((v['item'] as Map).cast<String, dynamic>()),
        DateTime.fromMillisecondsSinceEpoch((v['addedAt'] as num).toInt()),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> add(MediaItem item) => _store.record(item.key).put(_db, {
    'item': item.toJson(),
    'addedAt': DateTime.now().millisecondsSinceEpoch,
  });

  Future<void> remove(MediaItem item) => _store.record(item.key).delete(_db);

  Future<void> toggle(MediaItem item) async {
    final exists = await _store.record(item.key).exists(_db);
    exists ? await remove(item) : await add(item);
  }
}

final libraryStoreProvider = Provider<LibraryStore>(
  (ref) => LibraryStore(
    ref.watch(databaseProvider),
    ref.watch(currentProfileIdProvider),
  ),
);

/// The library saved on this device.
final localLibraryProvider = StreamProvider<List<LibraryEntry>>(
  (ref) => ref.watch(libraryStoreProvider).watchAll(),
);

/// The library shown in the app: the Simkl watchlist when Simkl is
/// connected, otherwise the local one.
final libraryProvider = Provider<AsyncValue<List<LibraryEntry>>>((ref) {
  if (ref.watch(simklConnectedProvider)) {
    return ref.watch(simklLibraryProvider);
  }
  return ref.watch(localLibraryProvider);
});

/// Adds and removes titles in whichever library is active. With Simkl the
/// change shows at once and is sent to Simkl in the background; the local
/// copy is kept in step so nothing is lost if Simkl is disconnected later.
class LibraryActions {
  LibraryActions(this._ref);
  final Ref _ref;

  Future<void> toggle(MediaItem item) async {
    final local = _ref.read(libraryStoreProvider);
    if (!_ref.read(simklConnectedProvider)) return local.toggle(item);
    final saved = _ref.read(libraryKeysProvider).contains(item.key);
    final simkl = _ref.read(simklProvider.notifier);
    final current = _ref.read(simklLibraryProvider).value ?? const [];
    // Optimistic update.
    final notifier = _ref.read(simklLibraryProvider.notifier);
    notifier.replace([
      if (!saved) LibraryEntry(item, DateTime.now()),
      for (final e in current)
        if (e.item.key != item.key) e,
    ]);
    try {
      if (saved) {
        await simkl.removeFromWatchlist(item);
        await local.remove(item);
      } else {
        await simkl.addToWatchlist(item);
        await local.add(item);
      }
    } catch (_) {
      notifier.replace(current); // Roll back.
      rethrow;
    }
  }
}

final libraryActionsProvider = Provider<LibraryActions>(LibraryActions.new);

/// Set of saved keys, for quick "is in library" checks on cards.
final libraryKeysProvider = Provider<Set<String>>((ref) {
  final entries = ref.watch(libraryProvider).value ?? const [];
  return {for (final e in entries) e.item.key};
});
