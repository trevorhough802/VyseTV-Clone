import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sembast/sembast.dart';

import '../features/library/library_store.dart';

import 'settings.dart';

/// Gradient pairs a profile can wear, picked in Manage profiles.
const profilePalettes = <List<Color>>[
  [Color(0xFF8FDBFF), Color(0xFF7E86FF)], // ice → indigo
  [Color(0xFFCF8DFF), Color(0xFF7E86FF)], // orchid → indigo
  [Color(0xFFFF9F7A), Color(0xFFFF6482)], // ember
  [Color(0xFF6EE7B7), Color(0xFF0EA5E9)], // lagoon
  [Color(0xFFFFD60A), Color(0xFFFF8A3D)], // sun
  [Color(0xFFB3C1D9), Color(0xFF5B6478)], // graphite
];

/// One person's space on a shared device: their own library, watch
/// history / Continue watching and Simkl account. Addons, TorBox, Torznab
/// and app settings stay shared.
@immutable
class Profile {
  const Profile({
    required this.id,
    required this.name,
    this.palette = 0,
    this.pin,
  });

  /// The profile that owns data created before profiles existed. Its
  /// stores keep their original names, so upgrading needs no migration.
  static const defaultId = 'default';

  final String id;
  final String name;
  final int palette;

  /// Optional 4-digit PIN asked for in "Who's watching?".
  final String? pin;

  bool get locked => pin != null && pin!.isNotEmpty;

  List<Color> get colors =>
      profilePalettes[palette.clamp(0, profilePalettes.length - 1)];

  String get initial {
    final t = name.trim();
    return t.isEmpty ? '?' : t.characters.first.toUpperCase();
  }

  /// [base] namespaced for this profile: the default profile keeps the
  /// bare name so existing data stays where it is.
  String scoped(String base) => scopedKey(base, id);

  static String scopedKey(String base, String id) =>
      id == defaultId ? base : '$base@$id';

  Profile copyWith({String? name, int? palette, String? pin, bool? clearPin}) =>
      Profile(
        id: id,
        name: name ?? this.name,
        palette: palette ?? this.palette,
        pin: clearPin == true ? null : (pin ?? this.pin),
      );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'palette': palette,
    if (locked) 'pin': pin,
  };

  factory Profile.fromJson(Map<String, dynamic> j) => Profile(
    id: j['id'] as String,
    name: (j['name'] as String?) ?? 'Profile',
    palette: (j['palette'] as num?)?.toInt() ?? 0,
    pin: j['pin'] as String?,
  );

  @override
  bool operator ==(Object other) =>
      other is Profile &&
      other.id == id &&
      other.name == name &&
      other.palette == palette &&
      other.pin == pin;

  @override
  int get hashCode => Object.hash(id, name, palette, pin);
}

@immutable
class ProfilesState {
  const ProfilesState(this.profiles, this.currentId);
  final List<Profile> profiles;
  final String currentId;

  Profile get current => profiles.firstWhere(
    (p) => p.id == currentId,
    orElse: () => profiles.first,
  );

  bool get multiple => profiles.length > 1;
}

/// Profiles and the active one, kept in shared_preferences.
class ProfilesNotifier extends Notifier<ProfilesState> {
  static const _listKey = 'profiles';
  static const _currentKey = 'currentProfile';
  static const maxProfiles = 6;

  /// Per-profile shared_preferences keys and sembast stores, removed
  /// when a profile is deleted.
  static const scopedPrefKeys = ['simklSession', 'recentSearches'];
  static const scopedStores = ['library', 'history'];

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
      list = [const Profile(id: Profile.defaultId, name: 'Me')];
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
    if (!state.profiles.any((p) => p.id == id)) return;
    _save(ProfilesState(state.profiles, id));
  }

  /// Adds a profile and returns it, or null when the limit is reached.
  Profile? add(String name, {int? palette}) {
    if (state.profiles.length >= maxProfiles) return null;
    final id = _newId();
    final profile = Profile(
      id: id,
      name: name.trim().isEmpty
          ? 'Profile ${state.profiles.length + 1}'
          : name.trim(),
      palette: palette ?? state.profiles.length % profilePalettes.length,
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

  /// Deletes a profile and its data. The last profile can't be deleted.
  /// Returns whether it was removed.
  Future<bool> delete(String id) async {
    if (state.profiles.length <= 1) return false;
    final rest = [
      for (final p in state.profiles)
        if (p.id != id) p,
    ];
    if (rest.length == state.profiles.length) return false;
    final prefs = ref.read(sharedPrefsProvider);
    for (final k in scopedPrefKeys) {
      await prefs.remove(Profile.scopedKey(k, id));
    }
    _save(
      ProfilesState(
        rest,
        state.currentId == id ? rest.first.id : state.currentId,
      ),
    );
    try {
      final db = ref.read(databaseProvider);
      for (final base in scopedStores) {
        await stringMapStoreFactory.store(Profile.scopedKey(base, id)).drop(db);
      }
    } catch (_) {
      // No database (tests) or already gone: nothing to clean up.
    }
    return true;
  }

  String _newId() {
    final r = Random();
    String id;
    do {
      id =
          'p${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}'
          '${r.nextInt(1 << 20).toRadixString(36)}';
    } while (state.profiles.any((p) => p.id == id));
    return id;
  }
}

final profilesProvider = NotifierProvider<ProfilesNotifier, ProfilesState>(
  ProfilesNotifier.new,
);

/// The active profile.
final currentProfileProvider = Provider<Profile>(
  (ref) => ref.watch(profilesProvider.select((s) => s.current)),
);

/// The active profile's id: watch this (not the whole profile) in
/// providers that only need to re-scope their data on a switch.
final currentProfileIdProvider = Provider<String>(
  (ref) => ref.watch(profilesProvider.select((s) => s.currentId)),
);

/// When "Who's watching?" is showing.
enum ProfileGate {
  hidden,

  /// At launch: a profile must be picked (and its PIN entered).
  launch,

  /// From the profile switcher: Escape returns to the current profile.
  switching,
}

/// Opens "Who's watching?" at launch when the device has more than one
/// profile (or the only one has a PIN), and again from the switcher.
class ProfileGateNotifier extends Notifier<ProfileGate> {
  @override
  ProfileGate build() {
    final s = ref.read(profilesProvider);
    return s.multiple || s.current.locked
        ? ProfileGate.launch
        : ProfileGate.hidden;
  }

  void open() => state = ProfileGate.switching;
  void close() => state = ProfileGate.hidden;
}

final profileGateProvider = NotifierProvider<ProfileGateNotifier, ProfileGate>(
  ProfileGateNotifier.new,
);
