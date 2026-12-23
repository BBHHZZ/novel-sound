import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/models/media_item.dart';
import 'package:fqapp/services/audio_download_store.dart';
import 'package:fqapp/services/cached_library.dart';
import 'package:fqapp/services/chapter_cache_store.dart';
import 'package:fqapp/services/comic_download_store.dart';
import 'package:fqapp/services/comic_downloads.dart';
import 'package:fqapp/services/drama_download_store.dart';
import 'package:fqapp/services/export_directory_preferences.dart';
import 'package:fqapp/services/media_export.dart';
import 'package:fqapp/widgets/book_export_dialog.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late CachedLibrary library;
  late ExportDirectorySelection destination;
  final png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
  );
  final videoBytes = [0, 0, 0, 16, ...ascii.encode('ftypisom0000')];
  final audioBytes = [0, 0, 0, 16, ...ascii.encode('ftypM4A 0000')];
  MediaItem item(String kind) => MediaItem(
    id: kind,
    title: '测试/$kind',
    kind: kind,
    author: '',
    cover: '',
    badge: '',
    ep: '',
  );
  Chapter chapter(String id) => Chapter(itemId: id, title: id, volumeName: '');

  setUp(() async {
    root = await Directory.systemTemp.createTemp('media-export-test');
    Hive.init(root.path);
    library = CachedLibrary(
      novels: ChapterCacheStore(),
      videos: HiveDramaDownloadStore(directoryResolver: () async => root),
      audio: HiveAudioDownloadStore(directoryResolver: () async => root),
      comics: ComicDownloads(
        store: ComicDownloadStore(directoryResolver: () async => root),
      ),
      videoKinds: () => {},
    );
    destination = ExportDirectorySelection(uri: p.join(root.path, 'out'));
  });
  tearDown(() async {
    await Hive.close();
    await root.delete(recursive: true);
  });
  Future<MediaExportResult> run(
    MediaItem source, {
    CachedContent? cached,
    ComicExportFormat format = ComicExportFormat.cbz,
    bool Function()? stop,
  }) => MediaExporter(library, destination, format).export(
    (item: source, cached: cached),
    stopped: stop ?? () => false,
    progress: (_) {},
  );

  Future<void> addVideo(String kind) async {
    final first = chapter('${kind}1');
    final second = chapter('${kind}2');
    await library.videos.ensureCatalogue(
      CachedDrama(
        id: kind,
        kind: kind,
        title: kind,
        cover: '',
        episodes: [first, second],
      ),
    );
    for (final (index, ch) in [first, second].indexed) {
      final file = File(
        p.join((await library.videos.directory()).path, '${ch.itemId}.mp4'),
      );
      await file.writeAsBytes(videoBytes);
      await library.videos.saveEpisode(
        CachedEpisode(
          seriesId: kind,
          itemId: ch.itemId,
          title: ch.title,
          index: index,
          keyHex: index == 0 ? 'protected' : '',
          height: 720,
          variantName: '',
          bytes: videoBytes.length,
          filePath: file.path,
          cachedAt: 1,
        ),
      );
    }
  }

  for (final kind in ['video', 'manju']) {
    test('$kind 书架按剧集 ID 找到缓存，跳过受保护内容，重名不覆盖', () async {
      await addVideo(kind);
      final source = item(kind).copyWith(id: 'episode', seriesId: kind);
      final result = await run(source);
      expect(result.failures.single, contains('受保护'));
      expect(result.paths.single, endsWith('第0002集_${kind}2.mp4'));
      expect(await File(result.paths.single).readAsBytes(), videoBytes);
      final duplicate = await run(source);
      expect(duplicate.paths.single, endsWith(' (2).mp4'));
      expect(await File(result.paths.single).readAsBytes(), videoBytes);
      final entry = (await library.load()).entries.single;
      final next = await run(entry.item, cached: entry);
      expect(next.paths.single, isNot(result.paths.single));
      expect(await File(next.paths.single).readAsBytes(), videoBytes);
    });
  }

  test('旧书架用 video 保存的漫剧按剧集 ID 匹配，其他来源同名 ID 不混用', () async {
    await addVideo('manju');
    final legacy = item('video').copyWith(seriesId: 'manju');
    expect((await run(legacy)).paths.single, endsWith('第0002集_manju2.mp4'));
    expect((await run(legacy.copyWith(source: 'other'))).saved, isFalse);
  });

  test('听书书架导出全部音色，下载管理只导出所选音色', () async {
    for (final tone in ['a', 'b']) {
      final file = File(
        p.join((await library.audio.directory()).path, 'voice__$tone.m4a'),
      );
      await file.writeAsBytes(audioBytes);
      await library.audio.ensureBook(
        CachedAudioBook(
          bookId: 'audio',
          title: '音频',
          cover: '',
          toneId: tone,
          chapters: [chapter('one'), chapter('voice')],
        ),
      );
      await library.audio.saveChapter(
        CachedAudioChapter(
          bookId: 'audio',
          itemId: 'voice',
          toneId: tone,
          title: 'voice',
          index: 1,
          keyHex: '',
          bytes: audioBytes.length,
          filePath: file.path,
          cachedAt: 1,
        ),
      );
    }
    final result = await run(item('audio'));
    expect(result.paths, hasLength(2));
    final entry = (await library.load()).entries.firstWhere(
      (e) => e.toneId == 'b',
    );
    final one = await run(entry.item, cached: entry);
    expect(one.paths.single, contains('音色b_第0002章'));
    expect(await File(one.paths.single).readAsBytes(), audioBytes);
  });

  test('漫画打包按完整话和页码排序，可另存原图，不串书源', () async {
    final source = item('manga');
    final store = library.comics.store;
    await store.saveCatalogue(source, [chapter('x'), chapter('y')]);
    for (final id in ['x', 'y']) {
      final pages = await store.chapter(source, id);
      await pages.prepare(2, 'v');
      await pages.put(0, png);
      if (id == 'y') await pages.put(1, png);
    }
    for (final format in [ComicExportFormat.cbz, ComicExportFormat.zip]) {
      final result = await run(source, format: format);
      expect(result.failures, isEmpty);
      expect(result.paths.single, endsWith('.${format.name}'));
      final archive = ZipDecoder().decodeBytes(
        await File(result.paths.single).readAsBytes(),
        verify: true,
      );
      expect(archive.files.map((f) => f.name), [
        '第0002话/0001.png',
        '第0002话/0002.png',
      ]);
      expect(archive.files.first.content, png);
    }
    final images = await run(source, format: ComicExportFormat.images);
    expect(images.paths, hasLength(2));
    expect(p.basename(p.dirname(images.paths.first)), '测试_manga');
    expect(await File(images.paths.last).readAsBytes(), png);
    expect((await run(source.copyWith(source: 'other'))).saved, isFalse);
    expect((await run(source, stop: () => true)).saved, isFalse);
  });

  testWidgets('跨类型导出队列在无缓存和部分失败后继续，并显示各项结果', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = ExportDirectoryPreferences.instance;
    prefs.resetForTest();
    addTearDown(prefs.resetForTest);
    await prefs.setCustomDirectory(
      uri: destination.uri!,
      displayPath: destination.uri!,
    );
    late List<CachedContent> entries;
    await tester.runAsync(() async {
      await addVideo('video');
      await addVideo('manju');
      final comic = item('manga');
      await library.comics.store.saveCatalogue(comic, [chapter('x')]);
      final pages = await library.comics.store.chapter(comic, 'x');
      await pages.prepare(1, 'v');
      await pages.put(0, png);
      entries = (await library.load()).entries;
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showBatchBookExportFlow(
                context,
                books: const [],
                library: library,
                media: [
                  (
                    item: item('audio'),
                    cached: CachedContent(
                      item: item('audio'),
                      chapters: const [],
                      cachedIds: const {},
                      bytes: 0,
                    ),
                  ),
                  for (final entry in entries)
                    (item: entry.item, cached: entry),
                ],
              ),
              child: const Text('导出'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('导出'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('export_start_button')));
    for (var i = 0; i < 200 && find.text('批量导出完成').evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('成功 1 项 · 部分完成 2 项 · 失败 1 项'), findsOneWidget);
    final names = Directory(
      destination.uri!,
    ).listSync().map((f) => p.extension(f.path));
    expect(names, unorderedEquals(['.mp4', '.mp4', '.cbz']));
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
  });
}
