import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fqapp/services/plugin_manager.dart';
import 'package:fqapp/services/plugin_media.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const plugin = InstalledPlugin(
    id: 'example',
    name: 'demo',
    version: '1',
    author: 'author',
    description: '',
    zipPath: '',
    capabilities: ['media', 'drama'],
    httpHosts: ['media.example.test'],
    signedRequestHosts: [],
    trustLevel: 'unsigned',
    enabled: true,
  );
  test('only declared HTTPS media and local chapter identities', () async {
    final media = PluginMedia(plugin, 'a', 'drama');
    expect(
      media.checkedUrl('https://media.example.test/test'),
      'https://media.example.test/test',
    );
    for (final url in [
      'http://media.example.test',
      'https://media.example.test.bad',
      'https://user@media.example.test',
      'https://media.example.test:8787',
      'file:///tmp/a',
      null,
    ]) {
      expect(() => media.checkedUrl(url), throwsStateError);
    }
    final row = PluginChapterItem.fromJson({'chapterId': '123'});
    final chapter = media.catalogue([
      row,
      row,
      PluginChapterItem.fromJson({}),
    ]).single;
    expect(chapter.itemId, isNot('123'));
    expect(media.bookId, isNot(PluginMedia(plugin, 'a', 'comic').bookId));
    await expectLater(media.video(chapter), throwsStateError);
  });
  final zip = Platform.environment['FQ_MEDIA_FIXTURE'];
  test('native plugin directory to all four media loaders', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('media-test-');
    addTearDown(() => dir.delete(recursive: true));
    final manager = PluginManager.instance;
    manager.documentsDirOverride = () async => dir;
    final installed = await manager.installZip(zip!);
    await manager.setActiveSource(installed.id);
    final book = (await manager.discover(
      installed,
      limit: 1,
    )).items.first.bookId;
    for (final channel in ['drama', 'motion_comic', 'audio', 'comic']) {
      final loader = PluginMedia(installed, book, channel);
      final chapter = loader
          .catalogue(await manager.chapters(installed, book))
          .single;
      if (channel == 'audio') {
        expect((await loader.audio(chapter.itemId)).url, endsWith('/file'));
      } else if (channel == 'comic') {
        expect((await loader.images(chapter)).single.url, endsWith('/frame'));
      } else {
        expect((await loader.video(chapter))['video_url'], endsWith('/file'));
      }
    }
    await manager.setEnabled(installed.id, false);
    await expectLater(
      manager.media(installed, book, 'episode', 'audio'),
      throwsStateError,
    );
  }, skip: zip == null);
}
