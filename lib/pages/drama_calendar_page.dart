import 'dart:async';

import 'package:material_ui/material_ui.dart';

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
    final store = DramaCalendar.instance;
    return Scaffold(
      appBar: AppBar(
        title: const Text('新剧日历'),
        actions: [
          TextButton(
            onPressed: () => _import(context),
            child: const Text('导入排期'),
          ),
        ],
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: store,
          builder: (context, _) {
            final entries = store.entries;
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Text(
                  '排期来自同系列剧预约或本机导入，时间按本地时区显示。预约后会在应用内提醒，离开应用时将在下次打开时提示。',
                ),
                if (entries.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 64),
                    child: Center(child: Text('暂无排期，可从同系列剧预约或导入排期')),
                  ),
                for (final (i, e) in entries.indexed) ...[
                  if (i == 0 ||
                      !DateUtils.isSameDay(entries[i - 1].date, e.date))
                    Padding(
                      padding: const EdgeInsets.only(top: 20, bottom: 6),
                      child: Text(
                        MaterialLocalizations.of(
                          context,
                        ).formatFullDate(e.date),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(e.title),
                    subtitle: Text(
                      TimeOfDay.fromDateTime(e.date).format(context),
                    ),
                    onTap: () {
                      if (!DramaFeaturePreferences.visible) return;
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => SeriesDetailPage(
                            seriesId: e.id,
                            title: e.title,
                            kind: e.kind,
                          ),
                        ),
                      );
                    },
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (e.date.isAfter(DateTime.now()) || e.remind)
                          TextButton(
                            onPressed: () =>
                                _update(context, () => store.toggle(e.id)),
                            child: Text(e.remind ? '取消提醒' : '预约'),
                          ),
                        IconButton(
                          tooltip: '移除排期',
                          icon: const Icon(Icons.close),
                          onPressed: () =>
                              _update(context, () => store.remove(e.id)),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            );
          },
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
