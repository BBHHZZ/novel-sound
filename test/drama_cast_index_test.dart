import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/models/drama_cast_index.dart';
import 'package:fqapp/models/series_detail.dart';
import 'package:fqapp/pages/drama_cast_page.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const a = CastMember(id: '11', actor: '同名', role: '主角');
  const b = CastMember(id: '12', actor: '同名');
  const unknown = CastMember(actor: '同名');
  test(
    'duplicate roles and homonyms stay distinct, mismatched records rejected',
    () {
      final index = DramaCastIndex();
      index.record(
        '1',
        const SeriesDetail(title: '甲', cast: [a, a, b, unknown]),
      );
      index.record('2', const SeriesDetail(title: '乙', cast: [a]));
      index.record(
        '3',
        const SeriesDetail(seriesId: '9', title: '误配', cast: [b]),
      );
      expect(index.ranking.map((row) => row.count), [2, 1]);
      expect(index.works(a).map((row) => row.id), ['2', '1']);
      expect(index.works(b).single.id, '1');
      expect(index.works(unknown), isEmpty);
    },
  );
  testWidgets('verified works and local leaderboard are reachable', (
    tester,
  ) async {
    DramaCastIndex.session.record(
      '1',
      const SeriesDetail(title: '甲', cast: [a]),
    );
    await tester.pumpWidget(const MaterialApp(home: DramaCastPage(person: a)));
    expect(find.text('甲'), findsOneWidget);
    await tester.tap(find.text('演员榜'));
    await tester.pumpAndSettle();
    expect(find.text('1 部'), findsOneWidget);
  });
}
