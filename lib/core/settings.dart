import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'profiles.dart';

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
    this.discordEnabled = true,
    this.discordClientId = '',
    this.autoUpdate = true,
    this.simklClientId = '',
  });

  /// Simkl AUTH V2 client id (simkl.com/settings/developer).
  final String simklClientId;

  /// TMDB v3 API key or v4 read token. Empty means use Cinemeta.
  final String tmdbKey;

  /// TorBox API key (used by the sources milestone).
  final String torboxKey;
  final bool autoplayTrailers;
  final bool trailerSound;
  final bool reduceMotion;

  /// Show what's playing in Discord (desktop only).
  final bool discordEnabled;

  /// Discord application id used for Rich Presence.
  final String discordClientId;

  /// Download and install new releases automatically.
  final bool autoUpdate;

  bool get hasTmdb => tmdbKey.trim().isNotEmpty;

  AppSettings copyWith({
    String? tmdbKey,
    String? torboxKey,
    bool? autoplayTrailers,
    bool? trailerSound,
    bool? reduceMotion,
    bool? discordEnabled,
    String? discordClientId,
    bool? autoUpdate,
    String? simklClientId,
  }) => AppSettings(
    tmdbKey: tmdbKey ?? this.tmdbKey,
    torboxKey: torboxKey ?? this.torboxKey,
    autoplayTrailers: autoplayTrailers ?? this.autoplayTrailers,
    trailerSound: trailerSound ?? this.trailerSound,
    reduceMotion: reduceMotion ?? this.reduceMotion,
    discordEnabled: discordEnabled ?? this.discordEnabled,
    discordClientId: discordClientId ?? this.discordClientId,
    autoUpdate: autoUpdate ?? this.autoUpdate,
    simklClientId: simklClientId ?? this.simklClientId,
  );
}

/// Settings persisted in shared_preferences on the user's device.
///
/// A TMDB key can also be baked in at build time for personal builds with
/// `--dart-define=TMDB_KEY=...`; it is never committed to the repo.
class SettingsNotifier extends Notifier<AppSettings> {
  static const _envTmdb = String.fromEnvironment('TMDB_KEY');
  static const _envTorbox = String.fromEnvironment('TORBOX_KEY');
  static const _envDiscord = String.fromEnvironment('DISCORD_CLIENT_ID');

  SharedPreferences get _p => ref.read(sharedPrefsProvider);

  /// Trailer sound is per profile; everything else here is per device.
  String _profile = Profile.defaultId;

  @override
  AppSettings build() {
    final p = ref.watch(sharedPrefsProvider);
    _profile = ref.watch(currentProfileIdProvider);
    return AppSettings(
      tmdbKey: p.getString('tmdbKey') ?? _envTmdb,
      torboxKey: p.getString('torboxKey') ?? _envTorbox,
      autoplayTrailers: p.getBool('autoplayTrailers') ?? true,
      trailerSound: p.getBool(profileScoped('trailerSound', _profile)) ?? false,
      reduceMotion: p.getBool('reduceMotion') ?? false,
      discordEnabled: p.getBool('discordEnabled') ?? true,
      discordClientId: p.getString('discordClientId') ?? _envDiscord,
      autoUpdate: p.getBool('autoUpdate') ?? true,
      simklClientId: p.getString('simklClientId') ?? '',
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
    _p.setBool(profileScoped('trailerSound', _profile), v);
    state = state.copyWith(trailerSound: v);
  }

  void setDiscordEnabled(bool v) {
    _p.setBool('discordEnabled', v);
    state = state.copyWith(discordEnabled: v);
  }

  void setDiscordClientId(String v) {
    _p.setString('discordClientId', v.trim());
    state = state.copyWith(discordClientId: v.trim());
  }

  void setAutoUpdate(bool v) {
    _p.setBool('autoUpdate', v);
    state = state.copyWith(autoUpdate: v);
  }

  void setSimklClientId(String v) {
    _p.setString('simklClientId', v.trim());
    state = state.copyWith(simklClientId: v.trim());
  }

  void setReduceMotion(bool v) {
    _p.setBool('reduceMotion', v);
    state = state.copyWith(reduceMotion: v);
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(
  SettingsNotifier.new,
);
