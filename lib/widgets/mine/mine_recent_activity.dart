import 'package:material_ui/material_ui.dart';

import '../../models/media_item.dart';
import '../../pages/cached_book_reader.dart';
import '../../pages/detail_page.dart';
import '../../services/audio_time_format.dart';
import '../../services/connectivity_status.dart';
import '../../services/drama_feature_preferences.dart';
import '../../services/imported_book_store.dart';
import '../../services/legado_reader_bridge.dart';
import '../../services/library_store.dart';
import '../../services/media_history_store.dart';
import '../../services/reading_progress.dart';
import '../../services/rss_reader_bridge.dart';
import '../home/home_design.dart';
import '../home/home_media_card.dart';
import '../settings/settings_widgets.dart';

MediaItem mineHistoryItem(Map<String, dynamic> entry) => MediaItem(
  id: historyContentId(entry),
  title: entry['title']?.toString() ?? '未知作品',
  cover: entry['cover']?.toString() ?? '',
  author: entry['author']?.toString() ?? '',
  badge: '',
  ep: entry['ep']?.toString() ?? '',
  kind: entry['kind']?.toString() ?? 'book',
  source: historySource(entry),
  seriesId: entry['seriesId']?.toString(),
  episodeId: entry['episodeId']?.toString(),
);

enum _Filter {
  all('全部'),
  book('小说'),
  video('短剧'),
  manga('漫画'),
  audio('听书');

  const _Filter(this.label);
  final String label;

  bool accepts(Map<String, dynamic> entry) {
    final kind = entry['kind']?.toString() ?? 'book';
    if (!DramaFeaturePreferences.allowsKind(kind)) return false;
    return this == all || (this == video ? isVideoKind(kind) : name == kind);
  }
}

/// The store already orders history by last use and de-duplicates by source,
/// media kind and content ID. Keep quick swipes in history, outside the preview.
bool _previewable(Map<String, dynamic> entry) =>
    entry['quickPreview'] != true && _Filter.all.accepts(entry);

class MineRecentActivity extends StatefulWidget {
  const MineRecentActivity({super.key, required this.history});
  final List<Map<String, dynamic>> history;

  @override
  State<MineRecentActivity> createState() => _MineRecentActivityState();
}

class _MineRecentActivityState extends State<MineRecentActivity> {
  _Filter _filter = _Filter.all;

  @override
  Widget build(BuildContext context) {
    if (!widget.history.any(_Filter.all.accepts)) {
      return const SizedBox.shrink();
    }
    final palette = HomePalette.of(context);
    final filter = _visibleFilter(_filter);
    final rows = widget.history
        .where(_previewable)
        .where(filter.accepts)
        .take(3);
    return Padding(
      padding: EdgeInsets.only(
        left: palette.isClassic && !palette.isMinimal ? 16 : 0,
        right: palette.isClassic && !palette.isMinimal ? 16 : 0,
        top: 12,
      ),
      child: Material(
        key: const Key('mine-recent'),
        color: palette.surface,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: palette.line),
          borderRadius: BorderRadius.circular(
            HomePalette.panelRadiusOf(context),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '最近使用',
                      style: TextStyle(
                        color: palette.ink,
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  TextButton(
                    key: const Key('mine-recent-all'),
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => _AllRecent(initial: filter),
                      ),
                    ),
                    style: TextButton.styleFrom(
                      foregroundColor: palette.muted,
                      padding: EdgeInsets.zero,
                    ),
                    child: const Text('查看全部'),
                  ),
                ],
              ),
              _Filters(
                selected: filter,
                onSelect: (value) => setState(() => _filter = value),
              ),
              if (rows.isEmpty)
                _NoRecords(preview: widget.history.any(filter.accepts)),
              for (final entry in rows) _RecentRow(entry: entry),
            ],
          ),
        ),
      ),
    );
  }
}

_Filter _visibleFilter(_Filter filter) =>
    !DramaFeaturePreferences.visible && filter == _Filter.video
    ? _Filter.all
    : filter;

class _AllRecent extends StatefulWidget {
  const _AllRecent({required this.initial});
  final _Filter initial;

  @override
  State<_AllRecent> createState() => _AllRecentState();
}

class _AllRecentState extends State<_AllRecent> {
  late _Filter _filter = widget.initial;

  @override
  Widget build(BuildContext context) {
    final store = LibraryStore.instance;
    return Scaffold(
      appBar: AppBar(title: const Text('最近使用')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListenableBuilder(
              listenable: Listenable.merge([
                store.historyListenable,
                DramaFeaturePreferences.instance.enabled,
              ]),
              builder: (context, _) {
                final filter = _visibleFilter(_filter);
                final records = store
                    .historySnapshot()
                    .where(filter.accepts)
                    .toList();
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: _Filters(
                        selected: filter,
                        onSelect: (value) => setState(() => _filter = value),
                      ),
                    ),
                    Expanded(
                      child: records.isEmpty
                          ? const Center(child: _NoRecords())
                          : ListView.builder(
                              key: ValueKey(filter),
                              padding: const EdgeInsets.all(16),
                              itemCount: records.length,
                              itemBuilder: (_, i) =>
                                  _RecentRow(entry: records[i]),
                            ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _NoRecords extends StatelessWidget {
  const _NoRecords({this.preview = false});
  final bool preview;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 18),
    child: Text(
      preview ? '短暂浏览的记录可在「查看全部」中找到' : '暂无使用记录',
      textAlign: TextAlign.center,
      style: TextStyle(color: HomePalette.of(context).muted),
    ),
  );
}

class _Filters extends StatelessWidget {
  const _Filters({required this.selected, required this.onSelect});
  final _Filter selected;
  final ValueChanged<_Filter> onSelect;

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final filter in _Filter.values)
            if (filter != _Filter.video || DramaFeaturePreferences.visible)
              Semantics(
                selected: filter == selected,
                button: true,
                child: InkWell(
                  key: ValueKey('mine-recent-${filter.name}-filter'),
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => onSelect(filter),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: filter == selected ? palette.soft : null,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        filter.label,
                        style: TextStyle(
                          color: filter == selected
                              ? palette.accentText
                              : palette.muted,
                          fontWeight: filter == selected
                              ? FontWeight.w600
                              : FontWeight.normal,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

class _RecentRow extends StatelessWidget {
  const _RecentRow({required this.entry});
  final Map<String, dynamic> entry;

  Future<void> _remove(BuildContext context, MediaItem item) async {
    final confirmed = await showSettingsConfirmDialog(
      context: context,
      title: '删除这条历史记录？',
      message: '将删除《${item.title}》的本地进度，保留书架和缓存。',
      destructive: true,
      confirmLabel: '删除',
    );
    if (!confirmed || !context.mounted) return;
    try {
      await LibraryStore.instance.removeHistoryEntry(
        item.id,
        item.kind,
        source: item.source,
      );
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('删除失败，请重试')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = mineHistoryItem(entry);
    final palette = HomePalette.of(context);
    final video = isVideoKind(item.kind);
    final audio = item.kind == 'audio';
    final verb = video
        ? '继续观看'
        : audio
        ? '继续收听'
        : '继续阅读';
    final progress = computeReadingProgress(kind: item.kind, history: entry);
    final position = (entry['position'] as num?)?.toInt() ?? 0;
    final chapter =
        (entry['lastChapterTitle'] ?? entry['chapterTitle'])?.toString() ?? '';
    final meta = [
      if (chapter.isNotEmpty && !video)
        chapter
      else if (progress.episode != null)
        '第${progress.episode! + 1}${progress.unit}'
      else
        homeKindLabel(item.kind),
      if ((video || audio) && position > 0)
        formatAudioTime(Duration(seconds: position)),
    ].join(' · ');
    final time = entry['time'] as int? ?? 0;
    final compact = MediaQuery.textScalerOf(context).scale(14) > 18;
    return InkWell(
      onTap: () => _resume(context, item),
      onLongPress: () => _remove(context, item),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: SizedBox(
                width: 40,
                height: 55,
                child: StoryCover(item: item, cacheWidth: 120),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: palette.ink,
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    meta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: palette.muted, fontSize: 12),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            if (compact)
              Icon(Icons.chevron_right, color: palette.muted)
            else
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    verb,
                    style: TextStyle(
                      color: palette.accentText,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (time > 0)
                    Text(
                      _since(time),
                      style: TextStyle(color: palette.muted, fontSize: 11),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

String _since(int time) {
  final date = DateTime.fromMillisecondsSinceEpoch(time);
  final elapsed = DateTime.now().difference(date);
  if (elapsed.inMinutes < 1) return '刚刚';
  if (elapsed.inHours < 1) return '${elapsed.inMinutes}分钟前';
  if (elapsed.inHours < 24) return '${elapsed.inHours}小时前';
  return '${date.month}月${date.day}日';
}

Future<void> _resume(BuildContext context, MediaItem item) async {
  if (await RssReaderBridge.openFromShelfOrHistory(context, item) ||
      !context.mounted) {
    return;
  }
  if (!ImportedBookStore.isLocalBookId(item.id) &&
      !LegadoReaderBridge.isLegadoItem(item)) {
    final offline =
        item.kind == 'manga' && !(await currentConnectivity()).online;
    if (!context.mounted) return;
    if (await openRecentBook(context, item, offlineOnly: offline) ||
        !context.mounted) {
      return;
    }
  }
  if (ModalRoute.isCurrentOf(context) == false) return;
  await openBookDetail(context, item, resume: true);
}
