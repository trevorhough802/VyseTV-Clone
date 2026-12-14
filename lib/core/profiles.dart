import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sembast/sembast.dart';

import '../features/library/library_store.dart';
import 'settings.dart';

/// One person who uses the app on this device. Each profile has its own
/// Library, watch history, Continue watching, Simkl account, recent
/// searches, trailer sound and audio/subtitle languages. Addons, TorBox,
/// Torznab, plugins and player tuning stay shared by the device.
@immutable
class Profile {
  const Profile({
    required this.id,
    required this.name,
    this.color = 0,
    this.pin,
  });

  /// [defaultId] for the profile that existed before profiles did, so its
  /// data keeps the original storage names and needs no migration.
  final String id;
  final String name;

  /// Index into [ProfileColors.all].
  final int color;

  /// Optional 4-digit PIN asked for when switching to this profile. It is a
  /// soft lock for shared devices (kids), not encryption.
  final String? pin;

  static const defaultId = 'default';

  bool get isDefault => id == defaultId;
  bool get locked => pin != null && pin!.isNotEmpty;

  String get initial =>
      name.trim().isEmpty ? '?' : name.trim().characters.first.toUpperCase();

  Profile copyWith({
    String? name,
    int? color,
    String? pin,
    bool clearPin = false,
  }) => Profile(
    id: id,
    name: name ?? this.name,
    color: color ?? this.color,
    pin: clearPin ? null : (pin ?? this.pin),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'color': color,
    if (pin != null) 'pin': pin,
  };

  factory Profile.fromJson(Map<String, dynamic> j) => Profile(
    id: j['id'] as String,
    name: (j['name'] as String?) ?? 'Profile',
    color: (j['color'] as int?) ?? 0,
    pin: j['pin'] as String?,
  );

  @override
  bool operator ==(Object other) =>
      other is Profile &&
      other.id == id &&
      other.name == name &&
      other.color == color &&
      other.pin == pin;

  @override
  int get hashCode => Object.hash(id, name, color, pin);
}

/// Avatar gradients, picked per profile. Drawn from the Lumen accent family
/// plus a few warmer tones so faces are easy to tell apart.
abstract final class ProfileColors {
  static const all = <List<Color>>[
    [Color(0xFF8FDBFF), Color(0xFF7E86FF)], // ice
    [Color(0xFF7E86FF), Color(0xFFCF8DFF)], // indigo
    [Color(0xFFCF8DFF), Color(0xFFFF6482)], // orchid
    [Color(0xFFFF9F6B), Color(0xFFFF5E7E)], // ember
    [Color(0xFFFFD86B), Color(0xFFFF9F43)], // gold
    [Color(0xFF5EF0B5), Color(0xFF34A8D3)], // mint
  ];

  static List<Color> of(int i) => all[i.abs() % all.length];
}

/// Storage name for per-profile data. The default profile keeps the plain
/// name so data saved before profiles existed is simply its data.
String profileScoped(String base, String profileId) =>
    profileId == Profile.defaultId ? base : '$base@$profileId';

/// Sembast stores that hold per-profile data.
const profileStores = ['library', 'history'];

/// Shared-preferences keys that hold per-profile data.
const profilePrefKeys = [
  'simklSession',
  'recentSearches',
  'trailerSound',
  'player.audioLang',
  'player.subLang',
];

@immutable
class ProfilesState {
  const ProfilesState(this.profiles, this.currentId);
  final List<Profile> profiles;
  final String currentId;

  Profile get current => profiles.firstWhere(
    (p) => p.id == currentId,
    orElse: () => profiles.first,
  );
}

class ProfilesNotifier extends Notifier<ProfilesState> {
  static const _listKey = 'profiles';
  static const _currentKey = 'currentProfile';
  static const maxProfiles = 8;

  @override
  ProfilesState build() {
    final p = ref.watch(sharedPrefsProvider);
    var list = <Profile>[];
    final raw = p.getString(_listKey);
    if (raw != null) {
      try {
        list = [
          for (final j in jsonDecode(raw) as List)
            Profile.fromJson((j as Map).cast<String, dynamic>()),
        ];
      } catch (_) {
        list = [];
      }
    }
    if (list.isEmpty) {
      list = const [Profile(id: Profile.defaultId, name: 'Me')];
    }
    final current = p.getString(_currentKey);
    return ProfilesState(
      list,
      list.any((e) => e.id == current) ? current! : list.first.id,
    );
  }

  void _save(ProfilesState s) {
    final p = ref.read(sharedPrefsProvider);
    p.setString(_listKey, jsonEncode([for (final e in s.profiles) e.toJson()]));
    p.setString(_currentKey, s.currentId);
    state = s;
  }

  void select(String id) {
    if (id == state.currentId || !state.profiles.any((p) => p.id == id)) {
      return;
    }
    _save(ProfilesState(state.profiles, id));
  }

  /// Adds a profile and returns it, or null when the limit is reached.
  Profile? add(String name, {int? color, String? pin}) {
    if (state.profiles.length >= maxProfiles) return null;
    final rnd = Random();
    String id;
    do {
      id =
          'p${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}'
          '${rnd.nextInt(1 << 16).toRadixString(36)}';
    } while (state.profiles.any((p) => p.id == id));
    final profile = Profile(
      id: id,
      name: name.trim().isEmpty ? 'Profile' : name.trim(),
      color: color ?? state.profiles.length % ProfileColors.all.length,
      pin: pin,
    );
    _save(ProfilesState([...state.profiles, profile], state.currentId));
    return profile;
  }

  void update(Profile profile) {
    _save(
      ProfilesState([
        for (final p in state.profiles) p.id == profile.id ? profile : p,
      ], state.currentId),
    );
  }

  /// Deletes a profile and everything saved for it. The last profile can't
  /// be deleted. Deleting the current one switches to the first remaining.
  Future<void> delete(String id) async {
    if (state.profiles.length <= 1) return;
    final rest = [
      for (final p in state.profiles)
        if (p.id != id) p,
    ];
    if (rest.length == state.profiles.length) return;
    _save(
      ProfilesState(
        rest,
        state.currentId == id ? rest.first.id : state.currentId,
      ),
    );
    final prefs = ref.read(sharedPrefsProvider);
    for (final k in profilePrefKeys) {
      await prefs.remove(profileScoped(k, id));
    }
    final db = ref.read(databaseProvider);
    for (final s in profileStores) {
      await stringMapStoreFactory.store(profileScoped(s, id)).drop(db);
    }
  }
}

final profilesProvider = NotifierProvider<ProfilesNotifier, ProfilesState>(
  ProfilesNotifier.new,
);

/// The active profile. Per-profile providers watch [currentProfileIdProvider]
/// so they rebuild on a switch.
final currentProfileProvider = Provider<Profile>(
  (ref) => ref.watch(profilesProvider).current,
);

final currentProfileIdProvider = Provider<String>(
  (ref) => ref.watch(currentProfileProvider.select((p) => p.id)),
);

/// Whether the full-screen "Who's watching?" picker is up. It opens at
/// launch when the device has more than one profile.
class ProfilePickerNotifier extends Notifier<bool> {
  @override
  bool build() => ref.read(profilesProvider).profiles.length > 1;

  void show() => state = true;
  void dismiss() => state = false;
}

final profilePickerProvider = NotifierProvider<ProfilePickerNotifier, bool>(
  ProfilePickerNotifier.new,
);
