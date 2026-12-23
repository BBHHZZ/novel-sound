import 'package:material_ui/material_ui.dart';
import '../widgets/drama_artwork.dart';
import '../widgets/home/home_design.dart';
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
    final person = widget.person;
    final p = HomePalette.of(context);
    return Scaffold(
      backgroundColor: p.canvas,
      appBar: AppBar(
        backgroundColor: p.canvas,
        centerTitle: true,
        title: Text(person == null ? '演员榜' : '演员主页'),
        actions: [
          if (person != null)
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: p.accentText),
              icon: const Icon(Icons.emoji_events_outlined, size: 18),
              onPressed: () => DramaCastPage.open(context),
              label: const Text('演员榜'),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 780),
            child: person == null ? _ranking(p) : _profile(person, p),
          ),
        ),
      ),
    );
  }

  Widget _ranking(HomePalette p) {
    final ranking = _index.ranking;
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
      itemCount: ranking.length + 1,
      itemBuilder: (context, i) {
        if (i == 0) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 18),
            child: Text(
              ranking.isEmpty ? '暂无演员资料' : '按本次使用中已加载的参演作品数排序，同一部剧只计一次。',
              style: TextStyle(color: p.muted),
            ),
          );
        }
        final row = ranking[i - 1];
        return ListTile(
          contentPadding: const EdgeInsets.symmetric(
            vertical: 5,
            horizontal: 6,
          ),
          leading: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 40,
                child: Text(
                  i.toString().padLeft(2, '0'),
                  style: TextStyle(
                    fontSize: 17,
                    fontFamily: 'Home Mono',
                    color: i <= 3 ? p.accentText : p.muted,
                  ),
                ),
              ),
              DramaPortrait(
                url: row.actor.avatar,
                initial: row.actor.initial,
                size: 44,
              ),
            ],
          ),
          title: Text(
            row.actor.actor,
            style: TextStyle(fontWeight: FontWeight.w600, color: p.ink),
          ),
          trailing: Text('${row.count} 部', style: TextStyle(color: p.muted)),
          onTap: () => DramaCastPage.open(context, row.actor),
        );
      },
    );
  }

  Widget _profile(CastMember person, HomePalette p) {
    final works = _index.works(person);
    final verified = DramaCastIndex.identifiable(person);
    final hasCovers = works.any((w) => w.detail.cover.isNotEmpty);
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          sliver: SliverList.list(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(22),
                child: Stack(
                  children: [
                    const Positioned.fill(child: DramaArtwork(banner: true)),
                    Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              DramaPortrait(
                                url: person.avatar,
                                initial: person.initial,
                                size: 76,
                              ),
                              const SizedBox(width: 16),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      person.actor.isEmpty
                                          ? '演职人员'
                                          : person.actor,
                                      style: TextStyle(
                                        color: p.ink,
                                        fontSize: 25,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 1,
                                      ),
                                    ),
                                    if (person.role.isNotEmpty) ...[
                                      const SizedBox(height: 5),
                                      Text(
                                        '饰演  ${person.role}',
                                        style: TextStyle(
                                          color: p.ink.withValues(alpha: .8),
                                          fontSize: 14,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                          if (person.intro.isNotEmpty) ...[
                            const SizedBox(height: 16),
                            Text(
                              person.intro,
                              style: TextStyle(
                                fontSize: 14,
                                height: 1.65,
                                color: p.ink.withValues(alpha: .84),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 22),
              if (!verified)
                const Text('暂无可核实的演员编号，无法关联其他作品。')
              else ...[
                Row(
                  children: [
                    Container(
                      width: 4,
                      height: 17,
                      decoration: BoxDecoration(
                        color: p.accentFill,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        '参演作品',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                          color: p.ink,
                        ),
                      ),
                    ),
                    Text(
                      '${works.length} 部',
                      style: TextStyle(fontSize: 14, color: p.muted),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
              ],
            ],
          ),
        ),
        if (verified) ...[
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverLayoutBuilder(
              builder: (context, constraints) {
                final wideText =
                    MediaQuery.textScalerOf(context).scale(14) > 20;
                final columns =
                    (constraints.crossAxisExtent /
                            (wideText ? 205 : (hasCovers ? 108 : 152)))
                        .floor()
                        .clamp(1, 5);
                final width =
                    (constraints.crossAxisExtent - (columns - 1) * 12) /
                    columns;
                final height = (width * (hasCovers ? 1.33 : .59)).clamp(
                  100.0,
                  245.0,
                );
                return SliverGrid.builder(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    mainAxisExtent:
                        height +
                        MediaQuery.textScalerOf(context).scale(44) +
                        26,
                    mainAxisSpacing: 14,
                    crossAxisSpacing: 12,
                  ),
                  itemCount: works.length,
                  itemBuilder: (context, i) {
                    final work = works[i];
                    final detail = work.detail;
                    return Material(
                      color: p.surface,
                      clipBehavior: Clip.antiAlias,
                      borderRadius: BorderRadius.circular(15),
                      child: InkWell(
                        onTap: () {
                          if (!DramaFeaturePreferences.visible) return;
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => SeriesDetailPage(
                                seriesId: work.id,
                                title: detail.title,
                                cover: detail.cover,
                              ),
                            ),
                          );
                        },
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  DramaArtwork(
                                    url: detail.cover,
                                    seed: detail.title,
                                  ),
                                  if (detail.episodeCount > 0)
                                    Positioned(
                                      bottom: 7,
                                      right: 7,
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          color: Colors.black54,
                                          borderRadius: BorderRadius.circular(
                                            5,
                                          ),
                                        ),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          child: Text(
                                            '${detail.episodeCount} 集',
                                            style: const TextStyle(
                                              fontSize: 11,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(
                                11,
                                10,
                                10,
                                11,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    detail.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: p.ink,
                                      fontSize: 15,
                                      height: 1.4,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    work.member.role.isEmpty
                                        ? '参演'
                                        : '饰 ${work.member.role}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: p.muted,
                                      fontSize: 13,
                                      height: 1.4,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 22, 16, 32),
            sliver: SliverList.list(
              children: [
                if (person.actor.isNotEmpty)
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 48),
                      backgroundColor: p.accentFill,
                      foregroundColor: p.onAccent,
                    ),
                    icon: const Icon(Icons.search_rounded, size: 20),
                    onPressed: _loading ? null : () => _find(person),
                    label: Text(_loading ? '正在核对演员…' : '搜索更多作品'),
                  ),
                const SizedBox(height: 10),
                Text(
                  _notice ?? '仅显示演员编号一致的已加载作品',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: p.muted),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
