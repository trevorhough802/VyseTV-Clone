import 'package:cinevora/core/settings.dart';
import 'package:cinevora/features/library/library_store.dart';
import 'package:cinevora/sources/plugins/plugin_repos.dart';
import 'package:cinevora/sources/stremio_addons.dart';
import 'package:cinevora/sources/torznab.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

AddonManifest addon(String id) => AddonManifest(
  transportUrl: 'https://$id.example/manifest.json',
  id: id,
  name: id,
  version: '1.0.0',
);

void main() {
  late ProviderContainer container;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = await databaseFactoryMemory.openDatabase(
      'undo-${DateTime.now().microsecondsSinceEpoch}',
    );
    container = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        databaseProvider.overrideWithValue(db),
      ],
    );
  });

  tearDown(() => container.dispose());

  test('torznab indexer comes back in its old place on undo', () {
    final n = container.read(torznabProvider.notifier);
    const a = TorznabIndexer(name: 'A', url: 'https://a');
    const b = TorznabIndexer(name: 'B', url: 'https://b');
    const c = TorznabIndexer(name: 'C', url: 'https://c');
    n
      ..add(a)
      ..add(b)
      ..add(c);
    final at = n.remove(b);
    expect(at, 1);
    expect(container.read(torznabProvider).map((i) => i.name), ['A', 'C']);
    n.restore(b, at);
    expect(container.read(torznabProvider).map((i) => i.name), ['A', 'B', 'C']);
    // A second undo never duplicates it.
    n.restore(b, at);
    expect(container.read(torznabProvider), hasLength(3));
    expect(n.remove(const TorznabIndexer(name: 'X', url: 'https://x')), -1);
  });

  test('addon comes back in its old place and is saved', () async {
    final n = container.read(addonsProvider.notifier);
    await Future<void>.delayed(Duration.zero); // initial load
    for (final (i, id) in ['a', 'b', 'c'].indexed) {
      await n.restore(addon(id), i);
    }
    final at = await n.remove(addon('a'));
    expect(at, 0);
    await n.restore(addon('a'), at);
    await n.restore(addon('a'), at);
    expect(container.read(addonsProvider).map((a) => a.id), ['a', 'b', 'c']);
  });

  test('plugin repo restore clamps a stale index', () async {
    final n = container.read(pluginReposProvider.notifier);
    await Future<void>.delayed(Duration.zero);
    const repo = PluginRepo(url: 'https://r', name: 'R', scrapers: []);
    await n.restore(repo, 5);
    expect(container.read(pluginReposProvider).single.url, 'https://r');
    expect(await n.remove(repo), 0);
    expect(container.read(pluginReposProvider), isEmpty);
  });
}
