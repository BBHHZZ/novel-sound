import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/models/media_item.dart';
import 'package:fqapp/pages/reader_page.dart';
import 'package:fqapp/services/app_theme.dart';
import 'package:fqapp/services/reader_device.dart';
import 'package:fqapp/services/reader_preferences.dart';
import 'package:fqapp/services/reader_style_store.dart';
import 'package:fqapp/widgets/reader/reader_appearance_sheet.dart';
import 'package:fqapp/widgets/reader/reader_floating_rail.dart';
import 'package:fqapp/widgets/reader/reader_page_curl.dart';
import 'package:fqapp/widgets/reader/settings/reader_settings_widgets.dart';
import 'package:fqapp/widgets/reader/settings/reader_turn_settings.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/controlled_player.dart';
import 'support/fakes.dart';
import 'support/reader_settings_nav.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDownAll(disposeReaderPortTestConfiguration);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ReaderStyleStore.instance.resetForTesting();
    einkModeNotifier.value = false;
  });

  tearDown(() async {
    einkModeNotifier.value = false;
    await ReaderStyleStore.instance.drainWritesForTesting();
    ReaderStyleStore.instance.resetForTesting();
  });

  group('墨水屏纸色预设下自定义背景图自洽', () {
    testWidgets('墨水屏纸色预设下选择自定义图片自动切离墨水屏预设并写入非 EInk 槽位', (tester) async {
      final changes = <ReaderPreferences>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReaderAppearanceSheet(
              initialValue: const ReaderPreferences(
                themePreset: ReaderThemePreset.eink,
              ),
              onChanged: changes.add,
              onPickFont: () async => null,
              onPickBackgroundImage: () async => const ReaderBackgroundImage(
                path: '/private/bg.png',
                name: 'bg.png',
              ),
              deviceAvailable: false,
              systemBrightness: null,
              onBrightness: (_) {},
              onBrightnessEnd: () {},
              onFollowSystem: () {},
              autoTurnActive: false,
              onAutoTurn: null,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await openReaderSettingsCategory(tester, 'theme');
      await tester.tap(find.byKey(const ValueKey('reader-theme-customImage')));
      await tester.pumpAndSettle();

      expect(changes, isNotEmpty);
      final latest = changes.last;
      expect(latest.themePreset, ReaderThemePreset.light);
      expect(latest.useCustomImage, isTrue);
      expect(latest.customImagePath, '/private/bg.png');
      expect(latest.style.integer('bgType'), 2);
      expect(latest.style.text('bgStr'), '/private/bg.png');
    });
  });

  group('翻页动效门控提示与浮动栏映射', () {
    test('浮动栏翻页索引与 ReaderPreferences 双向一致', () {
      const cases = <(int, ReaderPageMode, ReaderPageTurnStyle)>[
        (0, ReaderPageMode.paged, ReaderPageTurnStyle.cover),
        (1, ReaderPageMode.paged, ReaderPageTurnStyle.slide),
        (2, ReaderPageMode.paged, ReaderPageTurnStyle.curl),
        (3, ReaderPageMode.scroll, ReaderPageTurnStyle.slide),
        (4, ReaderPageMode.paged, ReaderPageTurnStyle.none),
        (5, ReaderPageMode.paged, ReaderPageTurnStyle.ink),
        (6, ReaderPageMode.paged, ReaderPageTurnStyle.softWipe),
        (7, ReaderPageMode.paged, ReaderPageTurnStyle.cloud),
      ];
      for (final (index, expectedMode, expectedStyle) in cases) {
        final applied = applyReaderFloatingPageAnim(
          const ReaderPreferences(instantSwipeTurn: true),
          index,
        );
        expect(applied.pageMode, expectedMode, reason: 'index=$index');
        if (expectedMode == ReaderPageMode.paged) {
          expect(applied.pageTurnStyle, expectedStyle, reason: 'index=$index');
          expect(applied.instantSwipeTurn, isFalse, reason: 'index=$index');
        }
        expect(
          readerFloatingPageAnimIndex(applied),
          index,
          reason: 'round-trip index=$index',
        );
      }
      expect(
        readerFloatingPageAnimIndex(
          const ReaderPreferences(
            pageMode: ReaderPageMode.paged,
            pageTurnStyle: ReaderPageTurnStyle.curl,
            instantSwipeTurn: true,
          ),
        ),
        4,
      );
    });

    testWidgets('系统关闭动画或墨水屏门控时翻页设置给出明确原因提示', (tester) async {
      Future<void> pumpTurnSettings({
        required ReaderPreferences value,
        bool disableAnimations = false,
        bool accessibleNavigation = false,
      }) async {
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(
                size: const Size(400, 800),
                disableAnimations: disableAnimations,
                accessibleNavigation: accessibleNavigation,
              ),
              child: Scaffold(
                body: ReaderSettingsTheme(
                  preset: value.themePreset,
                  child: ReaderTurnSettings(value: value, onChanged: (_) {}),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
      }

      // Normal state: no suppression notice.
      await pumpTurnSettings(
        value: const ReaderPreferences(pageTurnStyle: ReaderPageTurnStyle.curl),
      );
      expect(
        find.byKey(const ValueKey('reader-turn-motion-reason')),
        findsNothing,
      );

      // System disableAnimations: explains system animation off.
      await pumpTurnSettings(
        value: const ReaderPreferences(pageTurnStyle: ReaderPageTurnStyle.curl),
        disableAnimations: true,
      );
      expect(
        find.byKey(const ValueKey('reader-turn-motion-reason')),
        findsOneWidget,
      );
      expect(find.textContaining('系统已开启减弱动态效果或关闭动画'), findsOneWidget);

      // Accessible navigation: explains accessibility navigation.
      await pumpTurnSettings(
        value: const ReaderPreferences(
          pageTurnStyle: ReaderPageTurnStyle.cover,
        ),
        accessibleNavigation: true,
      );
      expect(find.textContaining('系统无障碍浏览已开启'), findsOneWidget);

      // E-ink paper preset: explains e-ink paper preset.
      await pumpTurnSettings(
        value: const ReaderPreferences(
          themePreset: ReaderThemePreset.eink,
          pageTurnStyle: ReaderPageTurnStyle.slide,
        ),
      );
      expect(find.textContaining('墨水屏纸色'), findsOneWidget);

      // Global e-ink mode: explains global e-ink mode.
      einkModeNotifier.value = true;
      await pumpTurnSettings(
        value: const ReaderPreferences(pageTurnStyle: ReaderPageTurnStyle.curl),
      );
      expect(find.textContaining('全局墨水屏模式已开启'), findsOneWidget);
      einkModeNotifier.value = false;

      // Explicit none: no suppression notice.
      await pumpTurnSettings(
        value: const ReaderPreferences(pageTurnStyle: ReaderPageTurnStyle.none),
        disableAnimations: true,
      );
      expect(
        find.byKey(const ValueKey('reader-turn-motion-reason')),
        findsNothing,
      );
    });

    testWidgets('阅读页从墨水屏纸色切回普通纸色后翻页特效（仿真）立即恢复', (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await const ReaderPreferences(
        themePreset: ReaderThemePreset.eink,
        pageMode: ReaderPageMode.paged,
        pageTurnStyle: ReaderPageTurnStyle.curl,
      ).save();
      await prepareReaderPortTestConfiguration(tester);

      final longBody = List.generate(
        80,
        (i) => '第 ${i + 1} 段正文内容用于保证单章分页数量大于两页，以便测试仿真翻页恢复。',
      ).join('\n\n');

      await pumpReaderWidget(
        tester,
        MaterialApp(
          home: ReaderPage(
            bookId: 'eink-recover-book',
            title: '翻页恢复测试',
            chapters: [Chapter(itemId: 'ch1', title: '第一章', volumeName: '')],
            startIndex: 0,
            localOnly: true,
            readerStore: ControlledReaderStore(),
            chapterLoader: (_) async => longBody,
          ),
        ),
      );
      await pumpReaderAndSettle(tester);

      // Open controls & appearance settings while on e-ink paper preset.
      await tester.tapAt(const Offset(200, 400));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('reader-settings')));
      await tester.pumpAndSettle();

      // Switch from e-ink paper back to light paper and keep curl style.
      await openReaderSettingsCategory(tester, 'theme');
      await tester.tap(find.byKey(const ValueKey('reader-theme-light')));
      await tester.pumpAndSettle();
      await backToReaderSettingsCategories(tester);
      await openReaderSettingsCategory(tester, 'turn');
      await tester.tap(find.byKey(const ValueKey('reader-turn-curl')));
      await tester.pumpAndSettle();

      // Close settings sheet and controls overlay.
      await closeReaderSettingsSheet(tester);
      await tester.tapAt(const Offset(200, 400));
      await tester.pumpAndSettle();

      // Tap right edge to turn page: ReaderPageCurl overlay must animate!
      await tester.tapAt(const Offset(360, 400));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(ReaderPageCurl), findsOneWidget);

      await tester.pumpAndSettle();
      expect(find.byType(ReaderPageCurl), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
