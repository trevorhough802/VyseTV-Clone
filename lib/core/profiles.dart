import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'settings.dart';

/// One person who watches on this device. Each profile has its own
/// Library, lists, watch history / Continue watching, recent searches, Simkl
/// account, trailer sound, preferred audio and subtitle languages, and
/// subtitle look and timing.
/// Addons, plugins, TorBox, Torznab and the rest of Settings are shared.
@immutable
class Profile {
  const Profile({
    required this.id,
    required this.name,
    this.color = 0,
    this.pin,
  });

  /// The profile everyone's existing data belongs to. Its stores and
  /// preference keys keep their original, un-suffixed names, so upgrading
  /// needs no data migration at all.
  static const defaultId = 'default';
  static const fallback = Profile(id: defaultId, name: 'Me');

  final String id;
  final String name;

  /// Index into [ProfilePalette.gradients].
  final int color;

  /// Optional 4-digit PIN asked for before switching to this profile.
  final String? pin;

  bool get locked => pin != null && pin!.isNotEmpty;
  bool get isDefault => id == defaultId;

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
    if (locked) 'pin': pin,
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

/// Avatar fills, picked to sit well on the dark Lumen background.
abstract final class ProfilePalette {
  static const gradients = <List<Color>>[
    [Color(0xFF5E5CE6), Color(0xFF0A84FF)],
    [Color(0xFFFF6482), Color(0xFFCF8DFF)],
    [Color(0xFF34D399), Color(0xFF0EA5E9)],
    [Color(0xFFFFB340), Color(0xFFFF5E3A)],
    [Color(0xFF8FDBFF), Color(0xFF7E86FF)],
    [Color(0xFFCF8DFF), Color(0xFF5E5CE6)],
  ];

  static List<Color> of(int i) => gradients[i % gradients.length];
  static Color glow(int i) => of(i).last;
}

/// Store and preference names for the current profile: unchanged for the
/// default profile, suffixed with `@<id>` for the others.
String profileScoped(String base, String profileId) =>
    profileId == Profile.defaultId ? base : '$base@$profileId';

@immutable
class ProfilesState {
  const ProfilesState({required this.profiles, required this.currentId});

  final List<Profile> profiles;
  final String currentId;

  Profile get current => profiles.firstWhere(
    (p) => p.id == currentId,
    orElse: () => profiles.first,
  );

  bool get hasMany => profiles.length > 1;
}

/// The profiles on this device and which one is active, kept in
/// shared_preferences.
class ProfilesNotifier extends Notifier<ProfilesState> {
  static const _listKey = 'profiles';
  static const _currentKey = 'profiles.current';
  static const maxProfiles = 8;

  /// Preference keys that belong to a profile (see [profileScoped]).
  static const scopedPrefKeys = [
    'simklSession',
    'trailerSound',
    'player.audioLang',
    'player.subLang',
    'player.subStyle',
    'recentSearches',
  ];

  /// Sembast stores that belong to a profile.
  static const scopedStores = [
    'library',
    'lists',
    'history',
    'subtitle_offsets',
  ];

  @override
  ProfilesState build() {
    final p = ref.watch(sharedPrefsProvider);
    var profiles = <Profile>[];
    final raw = p.getString(_listKey);
    if (raw != null) {
      try {
        profiles = [
          for (final j in jsonDecode(raw) as List)
            Profile.fromJson((j as Map).cast<String, dynamic>()),
        ];
      } catch (_) {
        profiles = [];
      }
    }
    if (!profiles.any((x) => x.isDefault)) {
      profiles.insert(0, Profile.fallback);
    }
    var current = p.getString(_currentKey) ?? Profile.defaultId;
    if (!profiles.any((x) => x.id == current)) current = Profile.defaultId;
    return ProfilesState(profiles: profiles, currentId: current);
  }

  void _save(ProfilesState s) {
    final p = ref.read(sharedPrefsProvider);
    p.setString(_listKey, jsonEncode([for (final x in s.profiles) x.toJson()]));
    p.setString(_currentKey, s.currentId);
    state = s;
  }

  /// Makes [id] the active profile. PIN checks happen in the UI first.
  void select(String id) {
    if (id == state.currentId || !state.profiles.any((p) => p.id == id)) {
      return;
    }
    _save(ProfilesState(profiles: state.profiles, currentId: id));
  }

  Profile add(String name, {int? color, String? pin}) {
    final id = _newId();
    final profile = Profile(
      id: id,
      name: name.trim().isEmpty
          ? 'Profile ${state.profiles.length + 1}'
          : name.trim(),
      color: color ?? state.profiles.length % ProfilePalette.gradients.length,
      pin: (pin?.isEmpty ?? true) ? null : pin,
    );
    _save(
      ProfilesState(
        profiles: [...state.profiles, profile],
        currentId: state.currentId,
      ),
    );
    return profile;
  }

  void update(Profile profile) => _save(
    ProfilesState(
      profiles: [
        for (final p in state.profiles) p.id == profile.id ? profile : p,
      ],
      currentId: state.currentId,
    ),
  );

  /// Removes a profile and its per-profile preferences. The default
  /// profile can't be removed. [onDeleteStores] clears its database stores.
  Future<void> remove(
    String id, {
    Future<void> Function(String storeName)? onDeleteStores,
  }) async {
    if (id == Profile.defaultId) return;
    final p = ref.read(sharedPrefsProvider);
    for (final k in scopedPrefKeys) {
      await p.remove(profileScoped(k, id));
    }
    if (onDeleteStores != null) {
      for (final s in scopedStores) {
        await onDeleteStores(profileScoped(s, id));
      }
    }
    _save(
      ProfilesState(
        profiles: [
          for (final x in state.profiles)
            if (x.id != id) x,
        ],
        currentId: state.currentId == id ? Profile.defaultId : state.currentId,
      ),
    );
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

/// The active profile's id. Per-profile providers watch this, so switching
/// profiles rebuilds them with the new profile's data.
final currentProfileIdProvider = Provider<String>(
  (ref) => ref.watch(profilesProvider.select((s) => s.currentId)),
);

final currentProfileProvider = Provider<Profile>(
  (ref) => ref.watch(profilesProvider.select((s) => s.current)),
);

/// Whether "Who's watching?" was answered since the app started, so it is
/// only shown once per launch.
final profileChosenProvider = NotifierProvider<ProfileChosen, bool>(
  ProfileChosen.new,
);

class ProfileChosen extends Notifier<bool> {
  @override
  bool build() => false;

  void set() => state = true;
}
