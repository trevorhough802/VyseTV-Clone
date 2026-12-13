import 'package:media_kit/media_kit.dart';

import '../core/diagnostics.dart';
import 'youtube_trailers.dart';

/// Opens a resolved trailer in [player] with the headers its client needs.
///
/// Separate audio is attached with mpv's `audio-add`: media_kit's
/// `setAudioTrack(AudioTrack.uri(...))` silently did nothing for these.
Future<void> openTrailer(
  Player player,
  TrailerStream s, {
  bool play = true,
}) async {
  final native = player.platform;
  final ua = s.headers['User-Agent'];
  if (native is NativePlayer && ua != null) {
    await native.setProperty('user-agent', ua);
  }
  final headers = Map.of(s.headers)..remove('User-Agent');
  await player.open(
    Media(s.video.toString(), httpHeaders: headers),
    play: play,
  );
  final audio = s.audio;
  if (audio == null) return;
  try {
    if (native is NativePlayer) {
      await native.command(['audio-add', audio.toString(), 'select']);
    } else {
      await player.setAudioTrack(AudioTrack.uri(audio.toString()));
    }
  } catch (e) {
    diag.warn('Trailers', 'Could not attach audio: $e');
  }
}
