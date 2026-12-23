import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../widgets/drama_artwork.dart';
import '../widgets/home/home_design.dart';
import '../services/drama_calendar.dart';
import '../services/drama_feature_preferences.dart';
import 'series_detail_page.dart';

class DramaCalendarPage extends StatelessWidget {
  const DramaCalendarPage({super.key});
  // Toolbar taps and the shell's reminder share the same playback handoff.
  static final _guards =
      <BuildContext, Future<void> Function(Future<void> Function())>{};

  static void registerPlayback(
    BuildContext owner,
    Future<void> Function(Future<void> Function()) guard,
  ) {
    _guards[owner] = guard;
  }

  static void unregisterPlayback(BuildContext owner) => _guards.remove(owner);

  static Future<void> open(BuildContext context) async {
    if (!DramaFeaturePreferences.visible) return;
    final navigator = Navigator.of(context);
    Future<void> push() async {
      if (!context.mounted ||
          !navigator.mounted ||
          !DramaFeaturePreferences.visible) {
        return;
      }
      await navigator.push(
        MaterialPageRoute<void>(builder: (_) => const DramaCalendarPage()),
      );
    }

    for (final entry in _guards.entries.toList().reversed) {
      if (entry.key.mounted &&
          Navigator.of(entry.key) == navigator &&
          ModalRoute.isCurrentOf(entry.key) == true) {
        return entry.value(push);
      }
    }
    await push();
  }

  Future<void> _update(
    BuildContext context,
    Future<void> Function() change,
  ) async {
    try {
      await change();
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('未能保存，请检查排期格式和数量（最多 500 条）')),
        );
      }
    }
  }

  Future<void> _import(BuildContext context) async {
    var value = '';
    final source = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('导入新剧排期'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('粘贴你有权使用的 JSON 排期。同一剧集会更新日期，保留已有的提醒。'),
              TextField(
                minLines: 3,
                maxLines: 6,
                onChanged: (s) => value = s,
                decoration: const InputDecoration(
                  hintText:
                      '[{"series_id":"123","title":"剧名","publish_at":"2027-01-01T12:00:00+08:00"}]',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, value),
            child: const Text('导入'),
          ),
        ],
      ),
    );
    if (source != null && context.mounted) {
      await _update(context, () => DramaCalendar.instance.merge(source));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = HomePalette.of(context);
    return Scaffold(
      backgroundColor: p.canvas,
      appBar: AppBar(
        backgroundColor: p.canvas,
        centerTitle: true,
        title: const Text('新剧日历'),
        actions: [
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: p.accentText),
            icon: const Icon(Icons.add_rounded, size: 20),
            onPressed: () => _import(context),
            label: const Text('导入排期'),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: _Schedule(
              onChange: (task) => _update(context, task),
              onImport: () => _import(context),
            ),
          ),
        ),
      ),
    );
  }
}

class _Schedule extends StatefulWidget {
  const _Schedule({required this.onChange, required this.onImport});
  final Future<void> Function(Future<void> Function()) onChange;
  final VoidCallback onImport;
  @override
  State<_Schedule> createState() => _ScheduleState();
}

class _ScheduleState extends State<_Schedule> {
  final store = DramaCalendar.instance;
  DateTime? _day;
  bool _onlyReserved = false;

  @override
  void initState() {
    super.initState();
    unawaited(store.load());
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final p = HomePalette.of(context);
      final entries = store.entries;
      final days = entries
          .map((e) => DateUtils.dateOnly(e.date))
          .toSet()
          .toList();
      final selected = days.contains(_day) ? _day : null;
      final visible = entries
          .where(
            (e) =>
                (!_onlyReserved || e.remind) &&
                (selected == null || DateUtils.isSameDay(e.date, selected)),
          )
          .toList();
      final reserved = entries.where((e) => e.remind).length;
      return ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        itemCount: visible.length + 2,
        itemBuilder: (context, index) {
          if (index == 0) {
            if (entries.isEmpty) return _empty(p, true);
            return _header(p, days, selected, reserved);
          }
          if (index == visible.length + 1) {
            if (entries.isEmpty) return const SizedBox.shrink();
            if (visible.isEmpty) return _empty(p, false);
            return Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Text(
                '时间按本地时区显示，离开应用后将在下次打开时提醒。',
                textAlign: TextAlign.center,
                style: TextStyle(color: p.muted, fontSize: 12, height: 1.6),
              ),
            );
          }
          final release = visible[index - 1];
          final first =
              index == 1 ||
              !DateUtils.isSameDay(release.date, visible[index - 2].date);
          final last =
              index == visible.length ||
              !DateUtils.isSameDay(release.date, visible[index].date);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (first)
                Padding(
                  padding: const EdgeInsets.only(top: 21, bottom: 11),
                  child: Row(
                    children: [
                      Container(
                        width: 4,
                        height: 16,
                        decoration: BoxDecoration(
                          color: p.accentFill,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          MaterialLocalizations.of(
                            context,
                          ).formatFullDate(release.date),
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: p.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              _releaseRow(p, release, first, last),
            ],
          );
        },
      );
    },
  );

  Widget _empty(HomePalette p, bool empty) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 60, horizontal: 16),
    child: Column(
      children: [
        Icon(Icons.calendar_month_outlined, size: 50, color: p.accentText),
        const SizedBox(height: 18),
        Text(
          empty ? '暂无排期' : '暂无符合条件的预约',
          style: TextStyle(
            color: p.ink,
            fontWeight: FontWeight.w600,
            fontSize: 18,
          ),
        ),
        if (empty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('从同系列剧预约，或导入本机排期。', style: TextStyle(color: p.muted)),
          ),
        const SizedBox(height: 16),
        OutlinedButton(
          onPressed: empty
              ? widget.onImport
              : () => setState(() {
                  _onlyReserved = false;
                  _day = null;
                }),
          child: Text(empty ? '导入新剧排期' : '查看全部'),
        ),
      ],
    ),
  );

  Widget _header(
    HomePalette p,
    List<DateTime> days,
    DateTime? selected,
    int count,
  ) {
    final current = selected ?? days.first;
    final multiMonth =
        days.first.month != days.last.month ||
        days.first.year != days.last.year;
    final scaler = MediaQuery.textScalerOf(context);
    final reduced =
        MediaQuery.sizeOf(context).width < 360 || scaler.scale(14) > 18;
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: Stack(
        children: [
          const Positioned.fill(child: DramaArtwork(banner: true)),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    Text(
                      multiMonth && selected == null
                          ? '全部排期'
                          : MaterialLocalizations.of(
                              context,
                            ).formatMonthYear(current),
                      style: TextStyle(
                        color: p.ink,
                        fontSize: reduced ? 18 : 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        foregroundColor: _onlyReserved
                            ? p.onAccent
                            : p.accentText,
                        backgroundColor: _onlyReserved
                            ? p.accentFill
                            : p.surface.withValues(alpha: .88),
                      ),
                      onPressed: () =>
                          setState(() => _onlyReserved = !_onlyReserved),
                      icon: Icon(
                        _onlyReserved
                            ? Icons.notifications_active_rounded
                            : Icons.notifications_none_rounded,
                        size: 17,
                      ),
                      label: Text(
                        '已预约 $count',
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                LayoutBuilder(
                  builder: (context, box) {
                    final minWidth = multiMonth
                        ? scaler.scale(15) * 5 + 6
                        : scaler.scale(20) * 2 + 6;
                    final n = days.length + 1;
                    final width = ((box.maxWidth - 8 * (n - 1)) / n).clamp(
                      minWidth,
                      minWidth > 86 ? minWidth : 86.0,
                    );
                    return SizedBox(
                      height: (scaler.scale(20) + scaler.scale(12)) * 1.5 + 17,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: n,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (context, i) {
                          final date = i == 0 ? null : days[i - 1];
                          final active = date == selected;
                          final color = active ? p.onAccent : p.ink;
                          return SizedBox(
                            width: width,
                            child: Material(
                              color: active
                                  ? p.accentFill
                                  : p.surface.withValues(alpha: .8),
                              borderRadius: BorderRadius.circular(14),
                              clipBehavior: Clip.antiAlias,
                              child: Semantics(
                                selected: active,
                                button: true,
                                child: InkWell(
                                  onTap: () => setState(() => _day = date),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      if (date == null) ...[
                                        Icon(
                                          Icons.calendar_month_outlined,
                                          size: 19,
                                          color: color,
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          '全部',
                                          style: TextStyle(
                                            color: color,
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ] else ...[
                                        Text(
                                          [
                                            '周一',
                                            '周二',
                                            '周三',
                                            '周四',
                                            '周五',
                                            '周六',
                                            '周日',
                                          ][date.weekday - 1],
                                          style: TextStyle(
                                            color: active ? color : p.muted,
                                            fontSize: 12,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          multiMonth
                                              ? '${date.month}/${date.day}'
                                              : date.day.toString().padLeft(
                                                  2,
                                                  '0',
                                                ),
                                          style: TextStyle(
                                            fontSize: multiMonth ? 15 : 20,
                                            fontWeight: FontWeight.w700,
                                            color: color,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _releaseRow(HomePalette p, DramaRelease e, bool first, bool last) {
    final canRemind = e.date.isAfter(DateTime.now()) || e.remind;
    final tight =
        MediaQuery.sizeOf(context).width < 355 ||
        MediaQuery.textScalerOf(context).scale(14) > 18;
    final time = TimeOfDay.fromDateTime(e.date).format(context);
    final shape = BorderRadius.vertical(
      top: Radius.circular(first ? 16 : 0),
      bottom: Radius.circular(last ? 16 : 0),
    );
    final action = TextButton.icon(
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        foregroundColor: e.remind ? p.muted : p.accentText,
        backgroundColor: e.remind
            ? p.soft
            : p.accentFill.withValues(alpha: .10),
      ),
      onPressed: () => widget.onChange(() => store.toggle(e.id)),
      icon: Icon(
        e.remind ? Icons.check_rounded : Icons.notifications_none_rounded,
        size: 16,
      ),
      label: Text(
        e.remind ? '已预约' : '预约',
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
    );
    return Material(
      key: ValueKey(e.id),
      color: p.surface,
      borderRadius: shape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          if (!DramaFeaturePreferences.visible) return;
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => SeriesDetailPage(
                seriesId: e.id,
                title: e.title,
                kind: e.kind,
                cover: e.cover,
              ),
            ),
          );
        },
        child: Column(
          children: [
            if (!first)
              Divider(indent: 78, endIndent: 14, height: 1, color: p.line),
            Padding(
              padding: const EdgeInsets.fromLTRB(13, 12, 0, 12),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(
                      width: 50,
                      height: 66,
                      child: DramaArtwork(seed: e.title, url: e.cover),
                    ),
                  ),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          e.title,
                          style: TextStyle(
                            color: p.ink,
                            fontWeight: FontWeight.w600,
                            fontSize: 15,
                            height: 1.45,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          '$time  ·  ${e.kind == "manju" ? "漫剧" : "短剧"}',
                          style: TextStyle(color: p.muted, fontSize: 12),
                        ),
                        if (tight && canRemind) action,
                      ],
                    ),
                  ),
                  if (!tight && canRemind) action,
                  PopupMenuButton<String>(
                    tooltip: '更多排期操作',
                    icon: Icon(
                      Icons.more_vert_rounded,
                      color: p.muted,
                      size: 19,
                    ),
                    onSelected: (_) =>
                        widget.onChange(() => store.remove(e.id)),
                    itemBuilder: (_) => [
                      const PopupMenuItem(value: 'remove', child: Text('移除排期')),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A single next-deadline timer, suspended while backgrounded or drama is hidden.
class DramaReminder with WidgetsBindingObserver {
  DramaReminder(this.context) {
    WidgetsBinding.instance.addObserver(this);
    _store.addListener(_schedule);
    DramaFeaturePreferences.visibility.addListener(_schedule);
    unawaited(_store.load().then((_) => _schedule()));
  }
  final BuildContext context;
  final _store = DramaCalendar.instance;
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _schedule();
  Timer? _timer;
  bool _disposed = false;
  bool _showing = false;
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _store.removeListener(_schedule);
    DramaFeaturePreferences.visibility.removeListener(_schedule);
    WidgetsBinding.instance.removeObserver(this);
  }

  void _schedule() {
    _timer?.cancel();
    if (_disposed ||
        _showing ||
        !DramaFeaturePreferences.visible ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    final next = _store.entries.where((e) => e.remind).firstOrNull;
    if (next == null) return;
    final delay = next.date.difference(DateTime.now());
    _timer = Timer(delay.isNegative ? Duration.zero : delay, _show);
  }

  Future<void> _show() async {
    if (_disposed || !context.mounted || !DramaFeaturePreferences.visible) {
      return;
    }
    final due = _store.due(DateTime.now());
    if (due.isEmpty) {
      _schedule();
      return;
    }
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    _showing = true;
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          due.length == 1
              ? '《${due.first.title}》已到预计上线时间'
              : '${due.length} 部预约剧已到预计上线时间',
        ),
        action: SnackBarAction(
          label: '查看',
          onPressed: () {
            if (context.mounted) DramaCalendarPage.open(context);
          },
        ),
      ),
    );
    try {
      await _store.acknowledge(due);
    } catch (_) {
      // Avoid continuously re-showing the reminder if the disk is full.
      return;
    } finally {
      _showing = false;
    }
    _schedule();
  }
}
