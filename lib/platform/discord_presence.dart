import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/settings.dart';
import '../sources/models.dart';
import 'discord_ipc.dart';

/// Builds the Rich Presence activity for what's playing.
Map<String, dynamic> buildActivity({
  required StreamRequest request,
  required Duration position,
  required Duration duration,
  required bool playing,
  DateTime? now,
}) {
  final item = request.item;
  final t = (now ?? DateTime.now()).millisecondsSinceEpoch;
  final code = request.isEpisode
      ? 'S${request.season} · E${request.episode}'
      : null;
  final state = [
    ?code,
    ?request.episodeTitle,
    if (!request.isEpisode && item.year != null) '${item.year}',
    if (!playing) 'Paused',
  ].join(' · ');

  String clip(String s, int max) =>
      s.length <= max ? s : '${s.substring(0, max - 1)}…';

  return {
    'type': 3, // "Watching"
    'details': clip(item.title, 128),
    if (state.isNotEmpty) 'state': clip(state, 128),
    if (playing && duration > Duration.zero)
      'timestamps': {
        'start': t - position.inMilliseconds,
        'end': t + (duration - position).inMilliseconds,
      },
    'assets': {
      if (item.posterUrl != null && item.posterUrl!.startsWith('https://'))
        'large_image': item.posterUrl,
      'large_text': clip(item.title, 128),
    },
    if (item.imdbId != null)
      'buttons': [
        {
          'label': 'View on IMDb',
          'url': 'https://www.imdb.com/title/${item.imdbId}/',
        },
      ],
    'instance': false,
  };
}

/// Pushes the current playback state to Discord, throttled, and clears it
/// when playback ends. A no-op on mobile or when disabled in Settings.
class DiscordPresence {
  DiscordPresence(this._ref);
  final Ref _ref;

  DiscordIpc? _ipc;
  String? _lastKey;
  DateTime _lastSent = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _pending;

  DiscordIpc? get _client {
    final s = _ref.read(settingsProvider);
    if (!DiscordIpc.supported ||
        !s.discordEnabled ||
        s.discordClientId.isEmpty) {
      return null;
    }
    if (_ipc?.clientId != s.discordClientId) {
      _ipc?.close();
      _ipc = DiscordIpc(s.discordClientId);
    }
    return _ipc;
  }

  /// Call on play/pause/seek and periodically. Identical states within a
  /// few seconds are skipped; Discord rate-limits to about 5 updates / 20s.
  void update({
    required StreamRequest request,
    required Duration position,
    required Duration duration,
    required bool playing,
    bool force = false,
  }) {
    final client = _client;
    if (client == null) {
      // Turned off (or the client id removed) mid-playback: take down the
      // presence that is already showing instead of leaving it stale.
      _retire();
      return;
    }
    final key = '${request.hashCode}|$playing|${duration.inSeconds}';
    final since = DateTime.now().difference(_lastSent);
    if (!force && key == _lastKey && since < const Duration(seconds: 30)) {
      return;
    }
    _pending?.cancel();
    // Pin the timestamps to when the position was read: the send can be
    // held back a few seconds by the rate limit, and computing them at send
    // time would make Discord's elapsed timer jump back by that delay.
    final at = DateTime.now();
    final wait = since < const Duration(seconds: 4)
        ? const Duration(seconds: 4) - since
        : Duration.zero;
    _pending = Timer(wait, () {
      _lastKey = key;
      _lastSent = DateTime.now();
      client.setActivity(
        buildActivity(
          request: request,
          position: position,
          duration: duration,
          playing: playing,
          now: at,
        ),
      );
    });
  }

  void _retire() {
    final old = _ipc;
    if (old == null) return;
    _ipc = null;
    _pending?.cancel();
    _lastKey = null;
    old.setActivity(null);
    old.close();
  }

  void clear() {
    _pending?.cancel();
    _lastKey = null;
    _ipc?.setActivity(null);
  }

  void dispose() {
    _pending?.cancel();
    _ipc?.close();
  }
}

final discordPresenceProvider = Provider<DiscordPresence>((ref) {
  final p = DiscordPresence(ref);
  ref.onDispose(p.dispose);
  return p;
});
