import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/media_item.dart';
import 'cached_library.dart';
import 'export_directory_preferences.dart';
import 'platform_channel.dart';

enum ComicExportFormat { cbz, zip, images }

/// A download row identifies one voice. A shelf item includes all cached voices.
typedef MediaExportItem = ({MediaItem item, CachedContent? cached});

class MediaExportResult {
  final List<String> paths = [];
  final List<String> failures = [];
  bool get saved => paths.isNotEmpty;
  String get detail => [
    if (Platform.isIOS && saved)
      '已通过系统分享面板导出 ${paths.length} 个文件'
    else if (paths.length == 1)
      paths.first,
    if (!Platform.isIOS && paths.length > 1)
      '已保存 ${paths.length} 个文件\n${p.dirname(paths.first)}',
    if (failures.isNotEmpty)
      '未导出 ${failures.length} 项，${failures.take(3).join('；')}${failures.length > 3 ? '…' : ''}',
  ].join('\n');
}

class MediaExporter {
  MediaExporter(this.library, this.directory, this.comicFormat);

  final CachedLibrary library;
  final ExportDirectorySelection directory;
  final ComicExportFormat comicFormat;
  Future<CachedLibrarySnapshot>? _inventory;

  Future<List<CachedContent>> _entries(MediaExportItem source) async {
    if (source.cached case final entry?) return [entry];
    final item = source.item;
    final snapshot = await (_inventory ??= library.load());
    final id = item.seriesId?.isNotEmpty == true ? item.seriesId! : item.id;
    final matches = snapshot.entries.where((entry) {
      if (entry.item.source != item.source) return false;
      if (item.kind == 'manga') {
        return entry.item.kind == 'manga' && item.id == entry.item.id;
      }
      // The drama store has a single catalogue per series ID. Older shelves
      // used 'video' for both kinds, even when the catalogue says 'manju'.
      return entry.item.id == id &&
          (entry.item.kind == item.kind ||
              (isVideoKind(item.kind) && isVideoKind(entry.item.kind)));
    }).toList();
    final category = switch (item.kind) {
      'manga' => '漫画',
      'audio' => '听书',
      _ => '短剧/漫剧',
    };
    if (matches.isEmpty && snapshot.failedKinds.contains(category)) {
      throw Exception('$category缓存读取失败，请重试');
    }
    return matches;
  }

  Future<MediaExportResult> export(
    MediaExportItem source, {
    required bool Function() stopped,
    required void Function(String) progress,
  }) async {
    final result = MediaExportResult();
    final entries = await _entries(source);
    if (entries.isEmpty || entries.every((e) => e.firstCachedIndex < 0)) {
      result.failures.add('暂无完整缓存，请先下载');
      return result;
    }
    if (!Platform.isIOS) {
      return _write(entries, source.item.title, result, stopped, progress);
    }
    // Keep the iOS share sheet independent of the cache lifetime and never
    // expose the application's Documents directory or internal cache names.
    final stage = await Directory.systemTemp.createTemp('media-export-');
    try {
      final writer = MediaExporter(
        library,
        ExportDirectorySelection(uri: stage.path),
        comicFormat,
      );
      await writer._write(
        entries,
        source.item.title,
        result,
        stopped,
        progress,
      );
      if (result.saved && !stopped()) {
        final path = await const MethodChannel(
          'fqapp/ios_files',
        ).invokeMethod<String>('shareMediaFiles', result.paths);
        if (path == null) {
          result.paths.clear();
          result.failures.add('已取消分享');
        }
      } else if (stopped()) {
        result.paths.clear();
      }
      return result;
    } finally {
      await stage.delete(recursive: true);
    }
  }

  Future<MediaExportResult> _write(
    List<CachedContent> entries,
    String rawTitle,
    MediaExportResult result,
    bool Function() stopped,
    void Function(String) progress,
  ) async {
    final title = _safe(rawTitle, 32);
    for (final entry in entries) {
      if (stopped()) break;
      if (entry.item.kind == 'manga') {
        await _comic(entry, title, result, stopped, progress);
        continue;
      }
      final audio = entry.item.kind == 'audio';
      final tone = entry.toneId;
      final root = await (audio
          ? library.audio.directory()
          : library.videos.directory());
      for (final (index, chapter) in entry.chapters.indexed) {
        if (stopped()) break;
        if (!entry.cachedIds.contains(chapter.itemId)) continue;
        final label = chapter.hasKnownIndex
            ? '第${_number(index)}${audio ? '章' : '集'}'
            : _safe(chapter.itemId, 14);
        final prefix = audio ? '${title}_音色${_safe(tone ?? '', 12)}' : title;
        progress('正在保存 $label');
        try {
          final String path;
          final int bytes;
          final bool protected;
          if (audio) {
            if (tone == null) throw const FormatException('缺少音色');
            final record = await library.audio.chapter(
              chapter.itemId,
              toneId: tone,
            );
            if (record == null ||
                record.itemId != chapter.itemId ||
                record.bookId != entry.item.id ||
                record.toneId != tone) {
              throw const FormatException('缓存已失效');
            }
            protected = record.keyHex.isNotEmpty;
            path = record.filePath;
            bytes = record.bytes;
          } else {
            final record = await library.videos.episode(chapter.itemId);
            if (record == null ||
                record.seriesId != entry.item.id ||
                record.itemId != chapter.itemId) {
              throw const FormatException('缓存已失效');
            }
            protected = record.keyHex.isNotEmpty;
            path = record.filePath;
            bytes = record.bytes;
          }
          if (protected) {
            result.failures.add('$label 为受保护内容');
            continue;
          }
          final file = await _ownedFile(root, path);
          if (bytes <= 0 || await file.length() != bytes) {
            throw const FormatException('文件不完整');
          }
          final ext = _mediaExtension(await _header(file), audio);
          if (stopped()) break;
          final suffix = chapter.title.isEmpty || chapter.title == label
              ? ''
              : '_${_safe(chapter.title, 12)}';
          result.paths.add(
            await _save(file, '${prefix}_$label$suffix.$ext', bytes),
          );
        } catch (error) {
          result.failures.add('$label ${_reason(error)}');
        }
      }
    }
    return result;
  }

  Future<void> _comic(
    CachedContent entry,
    String title,
    MediaExportResult result,
    bool Function() stopped,
    void Function(String) progress,
  ) async {
    final store = library.comics.store;
    final root = Directory(
      p.join((await store.directoryResolver()).path, 'offline-comics'),
    );
    final images = comicFormat == ComicExportFormat.images;
    final name = '$title.${comicFormat.name}';
    final temp = images
        ? null
        : await (Platform.isAndroid
                  ? await getTemporaryDirectory()
                  : Directory.systemTemp)
              .createTemp('comic-export-');
    final archive = temp == null ? null : File(p.join(temp.path, name));
    try {
      final encoder = archive == null
          ? null
          : (ZipFileEncoder()
              ..create(archive.path, level: ZipFileEncoder.store));
      var added = 0;
      try {
        for (final (index, chapter) in entry.chapters.indexed) {
          if (stopped()) return;
          if (!entry.cachedIds.contains(chapter.itemId)) continue;
          final folder = '第${_number(index)}话';
          final files = await store.chapter(entry.item, chapter.itemId);
          if (!files.complete) throw FormatException('$folder 缓存不完整');
          final pages = files.images;
          for (final (i, image) in pages.indexed) {
            if (stopped()) return;
            progress('$folder · 第 ${i + 1} / ${pages.length} 页');
            final file = await _ownedFile(root, image.localPath!);
            final ext = _imageExtension(await _header(file));
            final page = '${_number(i)}.$ext';
            if (encoder != null) {
              await encoder.addFile(
                file,
                '$folder/$page',
                ZipFileEncoder.store,
              );
            } else {
              result.paths.add(
                await _save(
                  file,
                  '${folder}_$page',
                  await file.length(),
                  folder: title,
                ),
              );
            }
            added++;
          }
        }
      } finally {
        await encoder?.close();
      }
      if (archive != null && added > 0 && !stopped()) {
        progress('正在保存 $name');
        result.paths.add(await _save(archive, name, await archive.length()));
      }
    } catch (error) {
      result.failures.add(_reason(error));
    } finally {
      await temp?.delete(recursive: true);
    }
  }

  static Future<File> _ownedFile(Directory root, String path) async {
    final file = File(path);
    if (!p.isWithin(
          await root.resolveSymbolicLinks(),
          await file.resolveSymbolicLinks(),
        ) ||
        await FileSystemEntity.type(path, followLinks: false) !=
            FileSystemEntityType.file) {
      throw const FormatException('缓存路径无效');
    }
    return file;
  }

  static String _number(int index) => (index + 1).toString().padLeft(4, '0');
  static String _safe(String text, int length) {
    final name = String.fromCharCodes(text.runes.take(length))
        .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), '_')
        .trim()
        .replaceAll(RegExp(r'^[. ]+|[. ]+$'), '');
    return name.isEmpty ? '未命名' : name;
  }

  static String _reason(Object error) =>
      error is FormatException ? error.message : '保存失败，请检查缓存、空间和目录权限';

  static Future<String> _header(File file) async {
    final input = await file.open();
    try {
      return String.fromCharCodes(await input.read(32));
    } finally {
      await input.close();
    }
  }

  static String _imageExtension(String h) {
    if (h.startsWith('\xff\xd8\xff')) return 'jpg';
    if (h.startsWith('\x89PNG')) return 'png';
    if (h.startsWith('GIF8')) return 'gif';
    if (h.length >= 12 && h.startsWith('RIFF') && h.startsWith('WEBP', 8)) {
      return 'webp';
    }
    if (h.contains('ftypavif')) return 'avif';
    if (h.contains('ftyphei')) return 'heic';
    throw const FormatException('无法识别漫画图片格式');
  }

  static String _mediaExtension(String h, bool audio) {
    if (h.length >= 12 && h.startsWith('ftyp', 4)) return audio ? 'm4a' : 'mp4';
    if (audio && h.startsWith('OggS')) return 'ogg';
    if (audio && h.startsWith('fLaC')) return 'flac';
    if (audio && h.startsWith('RIFF') && h.contains('WAVE')) return 'wav';
    if (audio &&
        h.startsWith('\xff') &&
        h.length > 1 &&
        (h.codeUnitAt(1) & 0xf6) == 0xf0) {
      return 'aac';
    }
    if (audio &&
        (h.startsWith('ID3') ||
            (h.startsWith('\xff') &&
                h.length > 1 &&
                h.codeUnitAt(1) >= 0xe0))) {
      return 'mp3';
    }
    throw const FormatException('无法识别媒体格式');
  }

  Future<String> _save(
    File file,
    String name,
    int size, {
    String? folder,
  }) async {
    if (Platform.isAndroid) {
      const channel = AppMethodChannel('fqapp/downloads');
      final response = await channel
          .invokeMapMethod<String, Object?>('saveMediaFile', {
            'sourcePath': file.path,
            'fileName': name,
            'size': size,
            'directoryUri': directory.uri,
            'folder': folder,
          });
      return response!['path']! as String;
    }
    final root = directory.isCustom
        ? Directory(directory.uri!)
        : await getDownloadsDirectory();
    if (root == null) throw const FormatException('请选择导出目录');
    final dir = folder == null ? root : Directory(p.join(root.path, folder));
    await dir.create(recursive: true);
    if (folder != null &&
        !p.isWithin(
          await root.resolveSymbolicLinks(),
          await dir.resolveSymbolicLinks(),
        )) {
      throw const FormatException('导出目录无效');
    }
    for (var n = 1; ; n++) {
      final target = File(
        p.join(
          dir.path,
          n == 1
              ? name
              : '${p.basenameWithoutExtension(name)} ($n)${p.extension(name)}',
        ),
      );
      try {
        await target.create(exclusive: true);
      } on PathExistsException {
        continue;
      }
      try {
        await file.openRead().pipe(target.openWrite());
        if (await target.length() != size) {
          throw const FormatException('缓存文件已变更');
        }
        return target.path;
      } catch (_) {
        await target.delete();
        rethrow;
      }
    }
  }
}
