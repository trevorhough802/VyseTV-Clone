import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sembast/sembast_io.dart';

import '../../core/profiles.dart';
import '../../metadata/models.dart';
import 'library_store.dart';

/// A named list the viewer made. Its titles don't have to be in the
/// Library.
class MediaList {
  const MediaList({
    required this.id,
    required this.name,
    required this.createdAt,
    this.pinned = false,
    this.items = const [],
  });

  final String id;
  final String name;
  final DateTime createdAt;

  /// Shown as a row on Home.
  final bool pinned;

  /// In the viewer's own order.
  final List<MediaItem> items;

  bool contains(MediaItem item) => items.any((i) => isSameTitle(i, item));

  MediaList copyWith({String? name, bool? pinned, List<MediaItem>? items}) =>
      MediaList(
        id: id,
        name: name ?? this.name,
        createdAt: createdAt,
        pinned: pinned ?? this.pinned,
        items: items ?? this.items,
      );

  Map<String, Object?> toJson() => {
    'name': name,
    'createdAt': createdAt.millisecondsSinceEpoch,
    'pinned': pinned,
    'items': [for (final i in items) i.toJson()],
  };

  /// Null when the record can't be read; unreadable titles are dropped.
  static MediaList? tryParse(String id, Map<String, Object?> j) {
    try {
      return MediaList(
        id: id,
        name: j['name']! as String,
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          (j['createdAt']! as num).toInt(),
        ),
        pinned: j['pinned'] == true,
        items: [for (final i in (j['items'] as List?) ?? const []) ?_item(i)],
      );
    } catch (_) {
      return null;
    }
  }

  static MediaItem? _item(Object? j) {
    try {
      return MediaItem.fromJson((j! as Map).cast<String, dynamic>());
    } catch (_) {
      return null;
    }
  }
}

/// Whether [a] and [b] are the same title. TMDB and Cinemeta use different
/// ids, so the IMDb id counts too.
bool isSameTitle(MediaItem a, MediaItem b) =>
    a.key == b.key ||
    (a.type == b.type && a.imdbId != null && a.imdbId == b.imdbId);

/// The current profile's lists.
class ListsStore {
  ListsStore(this._db, [String profileId = Profile.defaultId])
    : _store = stringMapStoreFactory.store(profileScoped(storeName, profileId));

  static const storeName = 'lists';

  final Database _db;
  final StoreRef<String, Map<String, Object?>> _store;

  /// Oldest first, so lists keep their place as new ones are added.
  Stream<List<MediaList>> watchAll() => _store
      .query(finder: Finder(sortOrders: [SortOrder('createdAt')]))
      .onSnapshots(_db)
      .map((s) => [for (final r in s) ?MediaList.tryParse(r.key, r.value)]);

  Future<MediaList> create(String name, {MediaItem? first}) async {
    final now = DateTime.now();
    final list = MediaList(
      id: await _store.generateKey(_db),
      name: name.trim(),
      createdAt: now,
      items: [?first],
    );
    await save(list);
    return list;
  }

  /// Writes [list] whole. Also brings back a deleted list.
  Future<void> save(MediaList list) =>
      _store.record(list.id).put(_db, list.toJson());

  Future<void> delete(String id) => _store.record(id).delete(_db);

  /// Changes the stored list in one step, so quick changes in a row never
  /// overwrite each other.
  Future<void> _update(String id, MediaList Function(MediaList) change) =>
      _db.transaction((txn) async {
        final record = _store.record(id);
        final raw = await record.get(txn);
        final list = raw == null ? null : MediaList.tryParse(id, raw);
        if (list != null) await record.put(txn, change(list).toJson());
      });

  Future<void> rename(String id, String name) =>
      _update(id, (l) => l.copyWith(name: name.trim()));

  Future<void> setPinned(String id, bool pinned) =>
      _update(id, (l) => l.copyWith(pinned: pinned));

  /// Adds [item] to the end of the list, or takes it out.
  Future<void> setContains(String id, MediaItem item, bool contains) => _update(
    id,
    (l) => l.contains(item) == contains
        ? l
        : l.copyWith(
            items: contains
                ? [...l.items, item]
                : [
                    for (final i in l.items)
                      if (!isSameTitle(i, item)) i,
                  ],
          ),
  );

  /// Moves [item] so it ends up at [index].
  Future<void> move(String id, MediaItem item, int index) => _update(id, (l) {
    final items = [
      for (final i in l.items)
        if (i.key != item.key) i,
    ];
    if (items.length == l.items.length) return l;
    items.insert(index.clamp(0, items.length), item);
    return l.copyWith(items: items);
  });
}

final listsStoreProvider = Provider<ListsStore>(
  (ref) => ListsStore(
    ref.watch(databaseProvider),
    ref.watch(currentProfileIdProvider),
  ),
);

final listsProvider = StreamProvider<List<MediaList>>(
  (ref) => ref.watch(listsStoreProvider).watchAll(),
);
