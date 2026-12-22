import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fqapp/models/media_item.dart';
import 'package:fqapp/services/desktop_platform.dart';
import 'package:fqapp/services/player_panel_preferences.dart';
import 'package:fqapp/widgets/video_player_chrome.dart';

import 'support/controlled_player.dart';

void main() {
  final button = find.byKey(const ValueKey('desktop-volume-button'));
  final slider = find.byKey(const ValueKey('desktop-volume-slider'));
  final popup = find.byKey(const ValueKey('desktop-volume-popup'));
  final wheel = <int>[];

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    wheel.clear();
    PlayerPanelPreferences.resetVolumeForTesting();
    PlayerPanelPreferences.setDefaultMute(false);
  });

  Future<ControlledNativePlayer> mount(
    WidgetTester tester, {
    bool short = false,
    bool mini = false,
    bool full = false,
    Size size = const Size(800, 600),
  }) async {
    await tester.binding.setSurfaceSize(size);
    final player = ControlledNativePlayer();
    await player.create('video', '');
    DesktopPlatform.fullscreen.value = full;
    if (mini) {
      DesktopPlatform.miniWindowMode.value = DesktopMiniWindowMode.player;
    }
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await player.dispose();
      DesktopPlatform.fullscreen.value = false;
      DesktopPlatform.miniWindowMode.value = DesktopMiniWindowMode.none;
      PlayerPanelPreferences.resetVolumeForTesting();
      PlayerPanelPreferences.setDefaultMute(false);
      await tester.binding.setSurfaceSize(null);
    });
    await tester.pumpWidget(
      MaterialApp(
        home: VideoPlayerChrome(
          player: player,
          title: '春天的故事',
          seriesTitle: '春天的故事',
          shortSeries: short,
          defaultMute: false,
          episodes: [Chapter(itemId: '1', title: '第 1 集', volumeName: '')],
          currentIndex: 0,
          duration: const Duration(minutes: 2),
          playing: true,
          enabled: true,
          onWheelNavigate: wheel.add,
          onPlaybackVolumeChanged: (value) async {
            PlayerPanelPreferences.selectVolume(value);
            await player.setVolume(value);
          },
          onSelectEpisode: (_) async {},
          onError: (_) {},
          child: const ColoredBox(color: Color(0xff284355)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return player;
  }

  Future<TestGesture> hover(WidgetTester tester) async {
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(button));
    await tester.pumpAndSettle();
    expect(slider.hitTestable(), findsOneWidget);
    return mouse;
  }

  for (final mode in [
    'normal',
    'short',
    'mini',
    'fullscreen',
    'short fullscreen',
  ]) {
    testWidgets('Windows $mode has a reachable vertical volume control', (
      tester,
    ) async {
      final mini = mode == 'mini';
      final player = await mount(
        tester,
        short: mode.contains('short'),
        mini: mini,
        full: mode.contains('fullscreen'),
        size: mini ? const Size(300, 169) : const Size(800, 600),
      );
      expect(button.hitTestable(), findsOneWidget);
      expect(slider, findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      expect(player.calls.last, 'volume:0.95');
      await tester.pump();
      final mouse = await hover(tester);
      expect(find.text('95%'), findsOneWidget);
      final bounds = tester.getRect(popup);
      expect(bounds.top, greaterThanOrEqualTo(0));
      expect(bounds.bottom, lessThanOrEqualTo(mini ? 169 : 600));
      await mouse.moveTo(tester.getCenter(slider));
      await tester.pump(const Duration(seconds: 4));
      await tester.tap(slider);
      await tester.pumpAndSettle();
      expect(find.text('50%'), findsOneWidget);
      expect(player.calls.last, 'volume:0.5');
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: tester.getCenter(slider),
          scrollDelta: const Offset(0, -20),
        ),
      );
      await tester.pump();
      expect(player.calls.last, 'volume:0.55');
      expect(wheel, isEmpty);
      await mouse.moveTo(tester.getCenter(button));
      await tester.pump();
      await tester.tap(button);
      await tester.pump();
      expect(player.calls.last, 'volume:0.0');
      await tester.tap(button);
      await tester.pump();
      expect(player.calls.last, 'volume:0.55');
      await mouse.moveTo(const Offset(3, 3));
      await tester.pump(const Duration(milliseconds: 100));
      expect(popup, findsOneWidget);
      await tester.pump(const Duration(milliseconds: 400));
      expect(popup, findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  }

  testWidgets(
    'resizing across 900 keeps the control and a drag outside the popup clamps the level',
    (tester) async {
      final player = await mount(tester, size: const Size(1200, 720));
      for (final width in [900, 899, 800]) {
        await tester.binding.setSurfaceSize(Size(width.toDouble(), 600));
        await tester.pumpAndSettle();
        expect(button.hitTestable(), findsOneWidget);
      }
      final mouse = await hover(tester);
      final center = tester.getCenter(slider);
      await mouse.moveTo(center);
      await mouse.down(center);
      await tester.pump();
      await mouse.moveTo(center - const Offset(0, 135));
      await tester.pump(const Duration(milliseconds: 500));
      expect(slider, findsOneWidget);
      expect(player.calls.last, 'volume:1.0');
      await mouse.moveTo(center + const Offset(0, 110));
      await tester.pump();
      expect(player.calls.last, 'volume:0.0');
      await mouse.up();
      await tester.pump(const Duration(milliseconds: 500));
      expect(slider, findsNothing);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets(
    'wheel adjusts only the hovered speaker and preserves episode navigation',
    (tester) async {
      final player = await mount(tester, short: true);
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: tester.getCenter(button),
          scrollDelta: const Offset(0, 10),
        ),
      );
      await tester.pump();
      expect(player.calls.last, 'volume:0.95');
      expect(wheel, isEmpty);
      await tester.sendEventToBinding(
        const PointerScrollEvent(
          position: Offset(380, 200),
          scrollDelta: Offset(0, 10),
        ),
      );
      await tester.pump();
      expect(wheel, [1]);
      expect(player.calls.last, 'volume:0.95');
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets(
    'macOS and Linux video controls drive the player',
    (tester) async {
      final player = await mount(tester, short: true);
      await hover(tester);
      await tester.tap(slider);
      await tester.pump();
      expect(player.calls.last, 'volume:0.5');
      await tester.pump(const Duration(seconds: 4));
      expect(slider.hitTestable(), findsOneWidget);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.linux,
      TargetPlatform.macOS,
    }),
  );

  testWidgets(
    'mobile keeps its native gestures',
    (tester) async {
      await mount(tester, short: true);
      expect(button, findsNothing);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );
}
