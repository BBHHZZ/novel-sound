import 'package:shared_preferences/shared_preferences.dart';
import '../models/audio_extra.dart';

class ListeningOptions {
  int rewind = 0;
  bool snap = true;
  String _key(String book, String name) => 'listen_v2_${book}_$name';
  Future<void> load(String book) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      rewind = (prefs.getInt(_key(book, 'rewind')) ?? 0).clamp(0, 60);
      snap = prefs.getBool(_key(book, 'snap')) ?? true;
    } catch (_) {
      /* Unavailable optional preferences never block playback. */
    }
  }

  Future<bool> save(String book) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return await prefs.setInt(_key(book, 'rewind'), rewind) &&
          await prefs.setBool(_key(book, 'snap'), snap);
    } catch (_) {
      return false;
    }
  }

  Duration resume(
    Duration position,
    int? pausedAt,
    SubtitleTrack track, {
    int? now,
  }) {
    if (rewind == 0 ||
        pausedAt == null ||
        pausedAt <= 0 ||
        (now ?? DateTime.now().millisecondsSinceEpoch) - pausedAt < 300000)
      return position;
    final ms = (position.inMilliseconds - rewind * 1000).clamp(
      0,
      position.inMilliseconds,
    );
    final target = Duration(milliseconds: ms);
    final cue = snap ? track.cueAt(target) : null;
    if (cue == null ||
        cue.startMs < 0 ||
        cue.startMs > ms ||
        ms - cue.startMs > 8000)
      return target;
    return Duration(milliseconds: cue.startMs);
  }
}
