import 'dart:async';
import 'dart:ffi' show Abi;
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:fqapp/models/audio_extra.dart';
import 'package:fqapp/services/offline_transcript.dart';
import 'package:fqapp/services/listening_session.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fqapp/models/chapter_media.dart';
import 'package:fqapp/models/media_item.dart';
import 'package:fqapp/pages/audio_page.dart';
import 'package:fqapp/services/audio_download_store.dart';
import 'package:fqapp/services/audio_preferences.dart';

import 'support/fakes.dart';

/// 只提供「已下载章节」查询能力的内存记录箱：离线优先这条链路不需要真实
/// Hive 箱参与。
class _MemoryAudioStore implements AudioDownloadStore {
  _MemoryAudioStore(this.dir);

  final Directory dir;
  final Map<String, CachedAudioChapter> chapters = {};

  @override
  bool isReady = true;

  @override
  final ValueNotifier<int> changes = ValueNotifier(0);

  @override
  Future<void> warmUp() async {}

  @override
  Future<Directory> directory() async => dir;

  @override
  Future<void> ensureBook(CachedAudioBook book) async {}

  @override
  Future<void> saveChapter(CachedAudioChapter chapter) async {
    chapters['${chapter.itemId}|${chapter.toneId}'] = chapter;
  }

  @override
  Future<bool> isDownloaded(String itemId, {required String toneId}) async =>
      chapters.containsKey('$itemId|$toneId');

  @override
  Future<CachedAudioChapter?> chapter(
    String itemId, {
    required String toneId,
  }) async => chapters['$itemId|$toneId'];

  @override
  Future<Set<String>> downloadedIds(
    String bookId, {
    required String toneId,
  }) async => {
    for (final entry in chapters.values)
      if (entry.bookId == bookId && entry.toneId == toneId) entry.itemId,
  };

  @override
  Future<void> removeChapter(String itemId, {required String toneId}) async {
    chapters.remove('$itemId|$toneId');
  }

  @override
  Future<void> removeBook(String bookId, {required String toneId}) async {
    chapters.removeWhere(
      (_, value) => value.bookId == bookId && value.toneId == toneId,
    );
  }

  @override
  Future<int> totalBytes() async => 0;
}

void main() {
  test('离线字幕识别仅在打包了 Vosk 的 Android 架构上可用', () {
    expect(OfflineTranscript.isSupported(abi: Abi.androidArm), isFalse);
    expect(OfflineTranscript.isSupported(abi: Abi.androidArm64), isTrue);
  });

  late Directory temp;
  late _MemoryAudioStore store;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    AudioPreferences.instance.resetForTest();
    temp = await Directory.systemTemp.createTemp('fqapp-audio-offline-');
    store = _MemoryAudioStore(temp);
  });

  tearDown(() async {
    try {
      await temp.delete(recursive: true);
    } catch (_) {}
  });

  CachedAudioChapter downloaded({
    String itemId = '1',
    String toneId = 'toneA',
    String keyHex = '00112233445566778899aabbccddeeff',
    bool withFile = true,
  }) {
    final file = File('${temp.path}${Platform.pathSeparator}$itemId.m4a');
    if (withFile) file.writeAsBytesSync(List<int>.filled(32, 9));
    return CachedAudioChapter(
      bookId: 'book',
      itemId: itemId,
      toneId: toneId,
      title: '第$itemId章',
      index: 0,
      keyHex: keyHex,
      bytes: 32,
      filePath: file.path,
      cachedAt: 1700000000000,
      durationMs: 90000,
    );
  }

  Widget app({
    required FakeNativePlayer player,
    required List<String> loads,
    SubtitleLoader? subtitleLoader,
  }) => MaterialApp(
    home: AudioPage(
      bookId: 'book',
      title: '测试听书',
      chapters: [
        Chapter(itemId: '1', title: '第1章', volumeName: ''),
        Chapter(itemId: '2', title: '第2章', volumeName: ''),
      ],
      initialToneId: 'toneA',
      historyStore: MemoryReaderStore(),
      downloadStore: store,
      subtitleLoader: subtitleLoader,
      voicesLoader: () async => const [],
      extrasLoader: (bookId) async => const AudioExtras(),
      sourceLoader: (itemId, {toneId}) async {
        loads.add('$itemId:$toneId');
        return AudioSource(
          itemId: itemId,
          url: 'https://cdn.invalid/$itemId.m4a',
          toneId: toneId ?? 'toneA',
          keyHex: 'ffeeddccbbaa99887766554433221100',
        );
      },
      playerFactory: () => player,
    ),
  );

  Future<void> waitForPlayback(
    WidgetTester tester,
    FakeNativePlayer player,
  ) async {
    // File.stat runs on the I/O service. Let the real event loop deliver it.
    for (var i = 0; i < 80; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      if (player.calls.any((call) => call.startsWith('create:'))) return;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    fail('Audio player did not receive a source');
  }

  const channel = MethodChannel('fqapp/offline_transcript');
  const words =
      '[[90,"第一张"],[1560,"今天"],[2040,"的"],[2160,"天气"],[2670,"很好"],[4020,"我们"],[4500,"一起去"],[5160,"公园"],[5580,"散步"]]';

  test('按本地模型的逐词时间戳分行并丢弃逆序和无效片段', () {
    final track = RecognizedTranscript.parse(words);
    expect(track.cues.map((c) => c.startMs), [90, 1560, 4020]);
    expect(track.cueAt(const Duration(seconds: 3))?.text, '今天的天气很好');
    expect(
      RecognizedTranscript.parse(
        '[[200,"甲"],[110,"乙"],[-1,"错误"],[300,"丙"]]',
      ).cues.single.text,
      '甲丙',
    );
  });

  test('取消后丢弃迟到的识别结果，不向识别器传递加密音频', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <String>[];
    final response = Completer<String>();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'recognize') return response.future;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final task = OfflineTranscript();
    expect((await task.read(downloaded(), cached: false)).isEmpty, isTrue);
    expect(calls, isEmpty);
    final pending = task.read(downloaded(keyHex: ''), cached: false);
    task.cancel();
    response.complete(words);
    expect((await pending).isEmpty, isTrue);
    expect(calls, ['recognize', 'cancel']);
  });

  for (final mode in ['cached', 'official', 'manual', 'automatic']) {
    testWidgets('离线字幕路径 $mode', (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      final calls = <String>[];
      if (mode == 'automatic') await OfflineTranscript().setAutomatic(true);
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'installed') return true;
        if (call.method == 'cached' && mode == 'cached') return words;
        if (call.method == 'recognize') return words;
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final player = FakeNativePlayer();
      store.chapters['1|toneA'] = downloaded(keyHex: '');
      await tester.pumpWidget(
        app(
          player: player,
          loads: [],
          subtitleLoader: (_, _) async => mode == 'official'
              ? const SubtitleTrack([SubtitleCue(startMs: 0, text: '官方字幕')])
              : SubtitleTrack.empty,
        ),
      );
      await waitForPlayback(tester, player);
      await tester.pumpAndSettle();
      if (mode == 'manual') {
        expect(calls, isNot(contains('recognize')));
        await tester.tap(find.byTooltip('更多'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('离线识别字幕'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('离线识别字幕'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('识别本章'));
        await tester.pumpAndSettle();
        expect(find.text('已生成 3 行字幕'), findsOneWidget);
        await tester.tap(find.text('查看同步字幕'));
        await tester.pumpAndSettle();
        expect(find.text('字幕由本机语音识别生成，可能存在误差'), findsOneWidget);
      }
      if (mode == 'official') {
        expect(calls, isEmpty);
        expect(ListeningSession.instance.subtitles?.cues.single.text, '官方字幕');
      } else {
        expect(
          ListeningSession.instance.subtitles?.cues.last.text,
          '我们一起去公园散步',
        );
        expect(
          calls.where((m) => m == 'recognize'),
          hasLength(mode == 'cached' ? 0 : 1),
        );
      }
      await tester.pumpWidget(const SizedBox.shrink());
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  }

  testWidgets('a downloaded chapter plays the local file, not the network', (
    tester,
  ) async {
    store.chapters['1|toneA'] = downloaded();
    final player = FakeNativePlayer();
    final loads = <String>[];

    await tester.pumpWidget(app(player: player, loads: loads));
    await waitForPlayback(tester, player);

    expect(loads, isEmpty, reason: '本地命中时不应再请求取流接口');
    expect(
      player.calls,
      contains(startsWith('create:file://')),
      reason: '播放器应拿到 file:// 地址走本地文件桥',
    );
    expect(player.createdKeys, contains('00112233445566778899aabbccddeeff'));
  });

  testWidgets('an unknown chapter still goes to the network loader', (
    tester,
  ) async {
    final player = FakeNativePlayer();
    final loads = <String>[];

    await tester.pumpWidget(app(player: player, loads: loads));
    await waitForPlayback(tester, player);

    expect(loads, ['1:toneA']);
    expect(player.calls, contains('create:https://cdn.invalid/1.m4a'));
  });

  testWidgets('a record whose file was deleted falls back to the network', (
    tester,
  ) async {
    final cached = downloaded(withFile: false);
    store.chapters['1|toneA'] = cached;
    final player = FakeNativePlayer();
    final loads = <String>[];

    await tester.pumpWidget(app(player: player, loads: loads));
    await waitForPlayback(tester, player);

    expect(loads, ['1:toneA']);
    expect(player.calls, contains('create:https://cdn.invalid/1.m4a'));
  });

  testWidgets('a download recorded for another tone is not reused', (
    tester,
  ) async {
    store.chapters['1|toneB'] = downloaded(toneId: 'toneB');
    final player = FakeNativePlayer();
    final loads = <String>[];

    await tester.pumpWidget(app(player: player, loads: loads));
    await waitForPlayback(tester, player);

    expect(loads, ['1:toneA']);
    expect(player.calls, contains('create:https://cdn.invalid/1.m4a'));
  });
}
