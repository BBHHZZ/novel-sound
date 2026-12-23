import 'package:material_ui/material_ui.dart';
import '../models/drama_cast_index.dart';
import '../models/series_detail.dart';
import '../services/api_client.dart';
import '../services/backend_transport.dart';
import '../services/drama_feature_preferences.dart';
import 'series_detail_page.dart';

class DramaCastPage extends StatefulWidget {
  const DramaCastPage({super.key, this.person});
  final CastMember? person;

  static void open(BuildContext context, [CastMember? actor]) {
    if (!DramaFeaturePreferences.visible) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => DramaCastPage(person: actor)),
    );
  }

  @override
  State<DramaCastPage> createState() => _DramaCastPageState();
}

class _DramaCastPageState extends State<DramaCastPage> {
  final _request = BackendRequest();
  final _index = DramaCastIndex.session;
  final _candidates = DramaCastCandidates();
  bool _loading = false;
  String? _notice;
  @override
  void dispose() {
    _request.cancel();
    super.dispose();
  }

  Future<void> _find(CastMember actor) async {
    if (_loading || !DramaFeaturePreferences.visible) return;
    setState(() {
      _loading = true;
      _notice = null;
    });
    final api = ApiClient.instance;
    final before = _index.works(actor).map((w) => w.id).toSet();
    try {
      await api.withCancellation(_request, () async {
        final tabs = await api.searchTabs(actor.actor, tabType: 11);
        final ids = {
          for (final tab in tabs)
            for (final item in tab.items)
              if (item.isLiveActionDrama) item.seriesId ?? item.id,
        }..removeAll(before);
        if (!mounted || !DramaFeaturePreferences.visible) return;
        await _candidates.check(ids, api.seriesDetailBatch);
      });
      if (!mounted) return;
      final found = _index
          .works(actor)
          .where((w) => !before.contains(w.id))
          .length;
      _notice = found == 0 ? '本次未找到更多可核实的作品' : '新增 $found 部作品';
    } catch (_) {
      _notice = '查询失败，请稍后重试';
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final actor = widget.person;
    final ranking = _index.ranking;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          actor?.actor.isNotEmpty == true
              ? actor!.actor
              : actor == null
              ? '演员榜'
              : '演职人员',
        ),
        actions: [
          if (actor != null)
            TextButton(
              onPressed: () => DramaCastPage.open(context),
              child: const Text('演员榜'),
            ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            if (actor == null) ...[
              const Text('按本次使用中已加载的参演作品数排序，同一部剧只计一次。'),
              if (ranking.isEmpty) const ListTile(title: Text('暂无演员资料')),
              for (final (i, row) in ranking.indexed)
                ListTile(
                  leading: Text('${i + 1}', style: text.titleMedium),
                  title: Text(row.actor.actor),
                  trailing: Text('${row.count} 部'),
                  onTap: () => DramaCastPage.open(context, row.actor),
                ),
            ] else ...[
              if (actor.intro.isNotEmpty)
                Text(actor.intro, style: text.bodyLarge),
              if (actor.role.isNotEmpty)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(child: Text(actor.initial)),
                  title: Text('饰演 ${actor.role}'),
                ),
              const SizedBox(height: 12),
              if (!DramaCastIndex.identifiable(actor))
                const Text('暂无可核实的演员编号，无法关联其他作品。')
              else ...[
                Text('参演作品', style: text.titleLarge),
                const Text('仅显示演员编号一致的已加载作品'),
                for (final work in _index.works(actor))
                  ListTile(
                    title: Text(work.detail.title),
                    subtitle: work.member.role.isEmpty
                        ? null
                        : Text('饰 ${work.member.role}'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () {
                      if (!DramaFeaturePreferences.visible) return;
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => SeriesDetailPage(
                            seriesId: work.id,
                            title: work.detail.title,
                            cover: work.detail.cover,
                          ),
                        ),
                      );
                    },
                  ),
                if (_notice != null) Text(_notice!),
                if (actor.actor.isNotEmpty)
                  OutlinedButton(
                    onPressed: _loading ? null : () => _find(actor),
                    child: Text(_loading ? '正在核对演员…' : '搜索更多作品'),
                  ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
