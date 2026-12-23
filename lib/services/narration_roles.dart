import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'narration_sentence.dart';

typedef DialogueLine = ({int start, int end, String suggested});

/// 使用朗读队列相同的 UTF-16 坐标。人名只是标注，不拼进朗读正文。
class NarrationRoles {
  NarrationRoles(this.bookId, this.chapterId, this.text, this.engine)
    : lines = _dialogues(text);

  final String bookId, chapterId, text;
  final String? engine;
  final List<DialogueLine> lines;
  bool enabled = false;
  final voices = <String, String>{};
  final manual = <int, String>{};
  final inferred = <int, String>{};
  static const fallback = '对话';
  static const narrator = '旁白';

  static final _quote = RegExp(r'“[^”\n]+”|「[^」\n]+」|『[^』\n]+』|"[^"\n]+"');
  static final _speaker = RegExp(
    r'(?:^|[。？！\n，：；])\s*([\u4e00-\u9fff]{2,4}?)(?:轻声|低声|笑着|冷冷地|大声)?(?:说道|问道|答道|喊道|笑道|道|说|问|答)[：:，,]?\s*$',
  );

  static List<DialogueLine> _dialogues(String text) {
    final lines = <DialogueLine>[];
    for (final m in _quote.allMatches(text)) {
      final before = text.substring((m.start - 32).clamp(0, m.start), m.start);
      final name = _speaker.firstMatch(before)?.group(1) ?? fallback;
      var cursor = m.start;
      while (cursor < m.end) {
        final range = nextSentenceRange(
          text,
          cursor,
          maxLength: (m.end - cursor).clamp(2, 300),
        );
        if (range == null || range.start >= m.end) break;
        final end = range.end.clamp(range.start + 1, m.end);
        lines.add((start: range.start, end: end, suggested: name));
        cursor = end;
      }
    }
    return lines;
  }

  String speaker(int i) => manual[i] ?? inferred[i] ?? lines[i].suggested;

  Set<String> get cast => <String>{
    fallback,
    for (var i = 0; i < lines.length; i++) speaker(i),
    ...voices.keys,
  }..remove(narrator);

  List<int> relatedLines(int i) {
    final source = speaker(i);
    if (source == fallback || source == narrator) return [i];
    return [
      for (var j = 0; j < lines.length; j++)
        if (j == i || (!manual.containsKey(j) && speaker(j) == source)) j,
    ];
  }

  /// 找到当前或下一个对白，把旁白和台词切开，暂停后从句中恢复也能匹配。
  ({int end, String? voice}) segment(int start, int end) {
    if (!enabled) return (end: end, voice: null);
    var lo = 0, hi = lines.length;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (lines[mid].end <= start) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    if (lo == lines.length) return (end: end, voice: null);
    final line = lines[lo];
    if (start < line.start) {
      return (end: end.clamp(start + 1, line.start), voice: null);
    }
    final name = speaker(lo);
    return (
      end: end.clamp(start + 1, line.end),
      voice: name == narrator ? null : voices[name] ?? voices[fallback],
    );
  }

  String get _bookKey => 'tts_roles_v1_$bookId';
  String get _voiceKey => 'tts_cast_v1_${jsonEncode([bookId, engine])}';
  String get _lineKey =>
      'tts_lines_v1_${sha256.convert(utf8.encode(jsonEncode([bookId, chapterId, text])))}';

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      enabled = prefs.getBool(_bookKey) ?? false;
      final cast = jsonDecode(prefs.getString(_voiceKey) ?? '{}');
      if (cast is Map) voices.addAll(cast.cast<String, String>());
      final saved = jsonDecode(prefs.getString(_lineKey) ?? '{}');
      if (saved is! Map) return;
      for (final key in ['manual', 'inferred']) {
        final map = saved[key];
        if (map is! Map) continue;
        for (final entry in map.entries) {
          final i = int.tryParse(entry.key.toString());
          if (i != null &&
              i >= 0 &&
              i < lines.length &&
              entry.value is String) {
            (key == 'manual' ? manual : inferred)[i] = entry.value as String;
          }
        }
      }
    } catch (_) {
      // 可选配置损坏不应阻止系统朗读。
      enabled = false;
    }
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    final data = jsonEncode({
      'manual': manual.map((i, name) => MapEntry('$i', name)),
      'inferred': inferred.map((i, name) => MapEntry('$i', name)),
    });
    if (!await prefs.setString(_voiceKey, jsonEncode(voices)) ||
        !await prefs.setString(_lineKey, data) ||
        !await prefs.setBool(_bookKey, enabled)) {
      throw StateError('角色配置保存失败');
    }
  }

  NarrationRoles draft() => NarrationRoles(bookId, chapterId, text, engine)
    ..enabled = enabled
    ..voices.addAll(voices)
    ..manual.addAll(manual)
    ..inferred.addAll(inferred);

  Map<int, String> get contexts {
    final result = <int, String>{};
    for (var i = 0; i < lines.length && result.length < 60; i++) {
      if (manual.containsKey(i) || inferred.containsKey(i)) continue;
      final line = lines[i];
      final before = text
          .substring((line.start - 50).clamp(0, line.start), line.start)
          .runes
          .toList()
          .reversed
          .take(24)
          .toList()
          .reversed;
      final phrase = text.substring(line.start, line.end).runes.take(100);
      final after = text.substring(line.end).runes.take(16);
      result[i] = jsonEncode({
        '上文': String.fromCharCodes(before),
        '台词': String.fromCharCodes(phrase),
        '下文': String.fromCharCodes(after),
      });
    }
    return result;
  }
}
