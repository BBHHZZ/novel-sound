part of '../../pages/audio_page.dart';

extension _ListeningTools on _AudioPageState {
  Future<void> _showListeningTools() async {
    final session = c;
    final id = session._bookId;
    final prefs = session._options;
    final history = await session._history
        .load(id)
        .catchError((Object _) => null);
    if (!mounted ||
        _session != session ||
        session._closed ||
        id != session._bookId)
      return;
    final marks = <AudioBookmark>[];
    final raw = history?['listeningPoints'];
    if (raw is List) {
      for (final p in raw.whereType<Map>()) {
        if (p['chapterId'] is! String ||
            p['toneId'] is! String ||
            p['position'] is! num ||
            p['time'] is! int)
          continue;
        final value = p['position'] as num;
        if (!value.isFinite || value < 0 || value > 864000) continue;
        marks.add(
          AudioBookmark(
            bookId: id,
            chapterId: p['chapterId'],
            title: p['chapterTitle']?.toString() ?? '未命名章节',
            toneId: p['toneId'],
            position: Duration(milliseconds: (value * 1000).round()),
            createdAt: p['time'],
            note: p['label']?.toString() ?? '上次收听',
          ),
        );
      }
    }
    final selected = await showHomeSheet<AudioBookmark>(
      context: context,
      title: '续听与回溯',
      contentPadding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
      children: [
        StatefulBuilder(
          builder: (ctx, refresh) {
            void change(VoidCallback action) {
              refresh(action);
              unawaited(
                prefs.save(session.request.bookId).then((ok) {
                  if (!ok && mounted) _bookmarkMessage('未能保存本书设置');
                }),
              );
            }

            return AudioSettingsCard(
              child: Column(
                children: [
                  SettingsRow(
                    icon: LucideIcons.rewind,
                    title: '暂停 5 分钟后回退',
                    subtitle: '仅本书，下次开始听时生效',
                    value: prefs.rewind == 0 ? '关闭' : '${prefs.rewind} 秒',
                  ),
                  Slider(
                    min: 0,
                    max: 60,
                    divisions: 60,
                    value: prefs.rewind.toDouble(),
                    onChanged: (n) => refresh(() => prefs.rewind = n.round()),
                    onChangeEnd: (n) => change(() => prefs.rewind = n.round()),
                  ),
                  SettingsRow(
                    icon: LucideIcons.captions,
                    title: '回到句首',
                    subtitle: '有同步字幕时最多再回退 8 秒',
                    trailing: SettingsSwitch(
                      value: prefs.snap,
                      semanticLabel: '回到句首',
                      onChanged: (v) => change(() => prefs.snap = v),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(4, 16, 4, 8),
          child: Text('最近听点'),
        ),
        if (marks.isEmpty) const Text('暂停、切章或大幅跳转后会保留最近 10 个位置。'),
        for (final mark in marks)
          SettingsRow(
            icon: LucideIcons.rewind,
            title: mark.title,
            subtitle: '${mark.note} · ${formatAudioTime(mark.position)}',
            onTap: () => Navigator.pop(context, mark),
          ),
      ],
    );
    if (selected != null && mounted && _session == session)
      await _goToMark(session, selected);
  }
}
