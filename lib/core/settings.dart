import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Overridden in main() with the loaded instance.
final sharedPrefsProvider = Provider<SharedPreferences>(
  (ref) => throw UnimplementedError('sharedPrefsProvider not overridden'),
);

class AppSettings {
  const AppSettings({
    this.tmdbKey = '',
    this.torboxKey = '',
    this.autoplayTrailers = true,
    this.trailerSound = false,
    this.reduceMotion = false,
  });

  /// TMDB v3 API key or v4 read token. Empty means use Cinemeta.
  final String tmdbKey;

  /// TorBox API key (used by the sources milestone).
  final String torboxKey;
  final bool autoplayTrailers;
  final bool trailerSound;
  final bool reduceMotion;

  bool get hasTmdb => tmdbKey.trim().isNotEmpty;

  AppSettings copyWith({
    String? tmdbKey,
    String? torboxKey,
    bool? autoplayTrailers,
    bool? trailerSound,
    bool? reduceMotion,
  }) => AppSettings(
    tmdbKey: tmdbKey ?? this.tmdbKey,
    torboxKey: torboxKey ?? this.torboxKey,
    autoplayTrailers: autoplayTrailers ?? this.autoplayTrailers,
    trailerSound: trailerSound ?? this.trailerSound,
    reduceMotion: reduceMotion ?? this.reduceMotion,
  );
}

/// Settings persisted in shared_preferences on the user's device.
///
/// A TMDB key can also be baked in at build time for personal builds with
/// `--dart-define=TMDB_KEY=...`; it is never committed to the repo.
class SettingsNotifier extends Notifier<AppSettings> {
  static const _envTmdb = String.fromEnvironment('TMDB_KEY');
  static const _envTorbox = String.fromEnvironment('TORBOX_KEY');

  SharedPreferences get _p => ref.read(sharedPrefsProvider);

  @override
  AppSettings build() {
    final p = ref.watch(sharedPrefsProvider);
    return AppSettings(
      tmdbKey: p.getString('tmdbKey') ?? _envTmdb,
      torboxKey: p.getString('torboxKey') ?? _envTorbox,
      autoplayTrailers: p.getBool('autoplayTrailers') ?? true,
      trailerSound: p.getBool('trailerSound') ?? false,
      reduceMotion: p.getBool('reduceMotion') ?? false,
    );
  }

  void setTmdbKey(String v) {
    _p.setString('tmdbKey', v.trim());
    state = state.copyWith(tmdbKey: v.trim());
  }

  void setTorboxKey(String v) {
    _p.setString('torboxKey', v.trim());
    state = state.copyWith(torboxKey: v.trim());
  }

  void setAutoplayTrailers(bool v) {
    _p.setBool('autoplayTrailers', v);
    state = state.copyWith(autoplayTrailers: v);
  }

  void setTrailerSound(bool v) {
    _p.setBool('trailerSound', v);
    state = state.copyWith(trailerSound: v);
  }

  void setReduceMotion(bool v) {
    _p.setBool('reduceMotion', v);
    state = state.copyWith(reduceMotion: v);
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(
  SettingsNotifier.new,
);
