part of 'reader_epub_document.dart';

/// A transient view of the physical chapter during import. Never store DOM
/// objects, paragraph indices or display offsets in the publication cache.
class EpubSectionText {
  EpubSectionText(
    ChapterContent content,
    String title,
    Map<String, (int, int)> anchors, {
    required this.exclude,
    required this.cover,
  }) {
    final body = content.withoutLeadingTitle(title).blocks;
    final starts = <int>[];
    final buffer = StringBuffer(title);
    var next = 0;
    for (final block in content.blocks) {
      if (next == body.length || !identical(body[next], block)) {
        starts.add(0);
        continue;
      }
      next++;
      if (buffer.isNotEmpty) buffer.write('\n');
      starts.add(buffer.length);
      buffer.write(block.readerText);
    }
    text = buffer.toString();
    for (final entry in anchors.entries) {
      final (block, character) = entry.value;
      if (block >= starts.length) continue;
      final offset = starts[block] + character;
      if (offset < text.length) offsets[entry.key] = offset;
    }
  }

  final bool exclude, cover;
  late final String text;
  final offsets = <String, int>{};
  static final _ignored = RegExp(r'[\s\uFFFC]');
  int count(int start, int end) =>
      text.substring(start, end).replaceAll(_ignored, '').runes.length;
}

class _OutlineEntry {
  _OutlineEntry(this.source);
  final ReaderEpubNavigationNode source;
  final children = <_OutlineEntry>[];
  final extra = <int>[];
  int? section, start, end;
  int words = 0;
  ReaderEpubNavigationNode freeze() => ReaderEpubNavigationNode(
    label: source.label,
    fragment: start == null ? null : source.fragment,
    sectionIndex: start == null ? null : section,
    start: start,
    end: end,
    words: start == null ? null : words,
    continuations: List.unmodifiable(extra),
    children: List.unmodifiable(children.map((v) => v.freeze())),
  );
}

/// Publisher chapters overlay the immutable spine. One section can own many
/// ranges and a range may continue through additional unlisted resources.
class EpubChapterIndex {
  static const version = 1;
  EpubChapterIndex._(this.roots) {
    void add(ReaderEpubNavigationNode n) {
      _numbers[n] = _numbers.length;
      if (n.start != null && n.sectionIndex != null) {
        _bySection.putIfAbsent(n.sectionIndex!, () => []).add(n);
        for (final i in n.continuations) {
          _bySection[i] = [n];
        }
        readable.add(n);
      }
      n.children.forEach(add);
    }

    roots.forEach(add);
    readable.sort((a, b) {
      final order = a.sectionIndex!.compareTo(b.sectionIndex!);
      return order == 0 ? a.start!.compareTo(b.start!) : order;
    });
    for (var i = 0; i < readable.length; i++) {
      _readableNumbers[readable[i]] = i;
    }
    for (final entries in _bySection.values) {
      entries.sort((a, b) => a.start!.compareTo(b.start!));
    }
  }

  final List<ReaderEpubNavigationNode> roots;
  final readable = <ReaderEpubNavigationNode>[];
  final _numbers = <ReaderEpubNavigationNode, int>{};
  final _readableNumbers = <ReaderEpubNavigationNode, int>{};
  int readableIndex(ReaderEpubNavigationNode node) => _readableNumbers[node]!;
  late final _sectionByChapter = {
    for (final entry in _chapterIds.entries) entry.value: entry.key,
  };
  ReaderEpubNavigationNode? forChapter(String id, int offset) =>
      at(_sectionByChapter[id] ?? -1, offset);
  final _bySection = <int, List<ReaderEpubNavigationNode>>{};
  int get count => _numbers.length;
  int numberOf(ReaderEpubNavigationNode node) => _numbers[node]!;

  // The reader resumes by physical ID and offset. Only the shelf presents
  // the publisher's ordinal, including structural rows visible in the TOC.
  Map<String, int> history(ReaderEpubNavigationNode node) => {
    'epubEpisode': numberOf(node),
    'epubChapterCount': count,
  };

  double progress(
    ReaderEpubNavigationNode node,
    String chapterId,
    int offset,
    int length,
  ) {
    final first = node.chapterId == chapterId;
    final start = first ? node.start! : 0;
    final end = first ? node.end! : length;
    final fraction = end <= start
        ? 0.0
        : ((offset - start) / (end - start)).clamp(0.0, 1.0);
    final part = first
        ? 0
        : node.continuations.indexWhere((i) => _chapterIds[i] == chapterId) + 1;
    return (numberOf(node) +
            (part + fraction) / (1 + node.continuations.length)) /
        count;
  }

  Map<int, String> _chapterIds = const {};
  List<ReaderEpubNavigationNode> section(int i) => _bySection[i] ?? const [];

  ReaderEpubNavigationNode? at(int sectionIndex, int offset) {
    final list = section(sectionIndex);
    if (list.isEmpty) return null;
    var low = 0, high = list.length;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (list[mid].start! <= offset) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return list[low == 0 ? 0 : low - 1];
  }

  EpubChapterIndex? bind(List<ReaderEpubSection> sections) {
    if (sections.any((s) => s.legacySource) ||
        _bySection.keys.any((i) => i < 0 || i >= sections.length)) {
      return null;
    }
    return EpubChapterIndex._(_bindEpubNavigation(roots, sections))
      .._chapterIds = {
        for (var i = 0; i < sections.length; i++) i: sections[i].chapterId,
      };
  }

  List<Object> toJson() => roots.map((e) => e.toJson()).toList();
  static EpubChapterIndex? decode(Object? data) {
    if (data is! List || data.isEmpty) return null;
    final result = EpubChapterIndex._([
      for (final raw in data) ReaderEpubNavigationNode.fromJson(raw as Map),
    ]);
    return result.readable.isEmpty ? null : result;
  }

  static EpubChapterIndex? build(
    List<ReaderEpubNavigationNode> navigation,
    List<EpubSectionText> sections,
    List<ParsedReaderEpubSection> files,
  ) {
    if (navigation.isEmpty) return null;
    final used = <(int, int)>{};
    int compare(_OutlineEntry a, _OutlineEntry b) {
      final order = a.section!.compareTo(b.section!);
      return order != 0 ? order : (a.start ?? -1).compareTo(b.start ?? -1);
    }

    _OutlineEntry? visit(ReaderEpubNavigationNode node) {
      final entry = _OutlineEntry(node);
      final i = node.sectionIndex;
      for (final child in node.children) {
        final value = visit(child);
        if (value != null) entry.children.add(value);
      }
      entry.children.sort(compare);
      final first = entry.children.firstOrNull;
      if (i != null && !sections[i].exclude && i != first?.section) {
        final offset = node.fragment == null
            ? 0
            : sections[i].offsets[node.fragment];
        if (offset != null && used.add((i, offset))) {
          entry.section = i;
          entry.start = offset;
        }
      }
      entry.section ??= first?.section;
      return entry.section == null ? null : entry;
    }

    final roots = navigation.map(visit).whereType<_OutlineEntry>().toList();
    if (roots.isEmpty) return null;
    final mapped = <int, List<_OutlineEntry>>{};
    void collect(_OutlineEntry e) {
      if (e.start != null) mapped.putIfAbsent(e.section!, () => []).add(e);
      e.children.forEach(collect);
    }

    roots.forEach(collect);
    _OutlineEntry? owner;
    for (var i = 0; i < sections.length; i++) {
      final source = sections[i];
      if (source.exclude) continue;
      final list = mapped[i];
      if (list == null) {
        // Preserve unlisted illustration and continuation pages in reading
        // order. An independent titled chapter must stay reachable as well.
        final title = files[i].title;
        if (owner != null && !source.cover && title == '第${i + 1}章') {
          owner.extra.add(i);
          owner.words += source.count(title.length, source.text.length);
          continue;
        }
        final page =
            _OutlineEntry(
                ReaderEpubNavigationNode(
                  label: source.cover ? '封面' : title,
                  children: const [],
                ),
              )
              ..section = i
              ..start = 0
              ..end = source.text.length
              ..words = source.count(title.length, source.text.length);
        roots.add(page);
        owner = page;
        continue;
      }
      list.sort(compare);
      for (var j = 0; j < list.length; j++) {
        final entry = list[j];
        final end = j + 1 < list.length
            ? list[j + 1].start!
            : source.text.length;
        entry.end = end;
        entry.words = source.count(entry.start!, end);
        owner = entry;
      }
    }
    roots.sort(compare);
    return EpubChapterIndex._(roots.map((e) => e.freeze()).toList());
  }
}
