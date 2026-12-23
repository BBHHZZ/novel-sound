part of '../pages/audio_page.dart';

extension _SkipActions on _AudioPlaybackController {
  Future<void> _matchDownloads(int generation, String item, String tone) async {
    if (!_smartSkip || _index < 1 || _duration.inSeconds < 60) return;
    final before = _chapters[_index - 1].itemId;
    final tracks = await Future.wait([
      _downloadedForTranscript(before, tone),
      _downloadedForTranscript(item, tone),
    ]);
    final a = tracks.first, b = tracks.last;
    if (!_current(generation) ||
        a == null ||
        b == null ||
        a.keyHex.isNotEmpty ||
        b.keyHex.isNotEmpty) {
      return;
    }
    final points = await matchLocalAudio(a.filePath, b.filePath, _duration);
    if (!_current(generation) ||
        !_smartSkip ||
        !points.isActive ||
        _index < 1 ||
        _chapters[_index - 1].itemId != before ||
        _toneId != tone ||
        _chapters[_index].itemId != item) {
      return;
    }
    if (_detectedGeneration != generation &&
        (_originalSubtitles.isEmpty || _subtitlesEstimated)) {
      _detected = points;
      _detectedGeneration = generation;
    }
  }

  void _notifySkip(Duration from, Duration to, {bool outro = false}) {
    final seconds = (to - from).inSeconds;
    if (seconds <= 0 || !_appActive || _onSkip == null) return;
    final item = _chapters[_index].itemId,
        book = _bookId,
        generation = _generation;
    final seek = _seekGeneration;
    final message = '已跳过${outro ? "片尾" : "片头"} $seconds 秒';
    _onSkip!(message, () async {
      if (_closed || book != _bookId) return;
      final index = _nullableChapterIndex(item);
      if (index == null) return;
      if (_generation == generation &&
          _seekGeneration == seek &&
          _index == index &&
          _ready) {
        _skipOutroFired = outro;
        await _seekTo(from);
        if (outro && _current(generation) && !_wantPlay && !_completed) {
          await _togglePlayback();
        }
      } else if (outro &&
          _lastAdvanceGeneration == _generation &&
          _index == index + 1 &&
          _generation == generation + 1 &&
          _seekGeneration == seek + 1) {
        await _openChapter(
          index,
          position: from,
          skipIntro: false,
          autoplay: _wantPlay,
          replayOutro: true,
        );
      }
    });
  }
}

extension _SkipMessage on _AudioPageState {
  void _displaySkip(String text, Future<void> Function() undo) {
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger.removeCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(text),
        duration: const Duration(seconds: 6),
        action: SnackBarAction(
          label: '撤销',
          onPressed: () {
            if (mounted) unawaited(undo());
          },
        ),
      ),
    );
  }
}
