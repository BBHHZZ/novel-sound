import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fqapp/pages/ai_reading/settings/ai_book_proofread_page.dart';
import 'package:fqapp/pages/reader_page.dart';
import 'package:fqapp/services/ai_reading/ai_book_proofread.dart';
import 'package:fqapp/services/imported_book_store.dart';
import 'package:fqapp/services/library_store.dart';
import 'package:fqapp/services/reader_chapter_order.dart';
import 'package:fqapp/services/shelf_store.dart';

import '../support/fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({
      'reader_scroll_chapter_mode': 'replace',
      'shelfLayout': 'list',
    });
  });

  tearDownAll(disposeReaderPortTestConfiguration);

  testWidgets('本地导入书的校对条目可以在阅读器中打开并读取本地正文', (tester) async {
    AiBookProofread.resetShared();
    addTearDown(AiBookProofread.resetShared);
    await prepareReaderPortTestConfiguration(tester);
    final imported = await tester.runAsync(() async {
      await LibraryStore.instance.init();
      await ShelfStore.instance.init();
      return ImportedBookStore.instance.importBytes(
        fileName: '本地校对阅读.txt',
        bytes: utf8.encode('第一章 开始\n本地校对阅读正文。\n\n第二章 继续\n更多本地正文。'),
      );
    });
    final book = imported!;
    final first = book.chapters.first;
    await tester.runAsync(
      () => ReaderChapterOrder.instance.setReversed(book.id, true),
    );
    addTearDown(() => ReaderChapterOrder.instance.setReversed(book.id, false));
    var priorIds = {first.itemId};
    await pumpReaderWidget(
      tester,
      MaterialApp(
        home: AiBookProofreadPage(
          bookId: book.id,
          title: book.title,
          aiReadyOverride: true,
          priorLoader: (_) async =>
              AiProofreadPriorHistory(cachedChapterIds: priorIds),
        ),
      ),
    );
    await pumpReaderAndSettle(tester);

    final entry = find.byKey(ValueKey('ai_proofread_entry_${first.itemId}'));
    expect(entry, findsOneWidget);
    await tester.tap(entry);
    await pumpReaderAndSettle(tester);
    expect(
      find.byKey(const ValueKey('ai_proofread_open_reader')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('ai_proofread_open_reader')));
    await pumpReaderAndSettle(tester);

    final reader = tester.widget<ReaderPage>(find.byType(ReaderPage));
    expect(reader.bookId, book.id);
    expect(reader.localOnly, isTrue);
    expect(reader.chapterLoader, isNotNull);
    // 阅读页自行应用目录顺序，传进去的必须是源顺序目录与源顺序索引。
    expect(
      reader.chapters.map((chapter) => chapter.itemId).toList(),
      book.chapters.map((chapter) => chapter.itemId).toList(),
    );
    expect(reader.startIndex, 0);
    final text = await tester.runAsync(() => reader.chapterLoader!(first));
    expect(text, contains('本地校对阅读正文'));
    expect(find.textContaining('本地校对阅读正文'), findsOneWidget);

    // Save an actual paragraph edit while the proofread route is still
    // mounted underneath, then return through the reader navigation path.
    final retired = AiBookProofread.retained(book.id)!;
    final paragraph = find.textContaining('本地校对阅读正文');
    final rect = tester.getRect(paragraph);
    await tester.longPressAt(Offset(rect.left + 45, rect.top + 12));
    await pumpReaderAndSettle(tester);
    final edit = find.byKey(const ValueKey('reader-action-edit'));
    expect(edit, findsOneWidget);
    await tester.ensureVisible(edit);
    await tester.tap(edit);
    await pumpReaderAndSettle(tester);
    expect(find.text('编辑正文段落'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '编辑后的本地校对阅读正文。');
    priorIds = <String>{};
    await tester.tap(find.widgetWithText(FilledButton, '保存'));
    await pumpReaderAndSettle(tester);
    expect(retired.isRetired, isTrue);
    await tester.runAsync(() => retired.start());
    expect(retired.phase, AiProofreadPhase.idle);

    Navigator.of(tester.element(find.byType(ReaderPage))).pop();
    await pumpReaderAndSettle(tester);
    expect(find.byType(AiBookProofreadPage), findsOneWidget);
    expect(entry, findsNothing);
    final fresh = AiBookProofread.retained(book.id)!;
    expect(identical(retired, fresh), isFalse);
    expect(fresh.isRetired, isFalse);
    expect(fresh.entries, isEmpty);
    expect(
      fresh.chapters.map((c) => c.itemId).toSet(),
      book.chapters.map((c) => c.itemId).toSet(),
    );
    fresh.restoreCached({book.chapters.last.itemId});
    await pumpReaderAndSettle(tester);
    expect(
      find.byKey(ValueKey('ai_proofread_entry_${book.chapters.last.itemId}')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    await pumpReaderWidget(tester, const SizedBox.shrink());
    await pumpReaderAndSettle(tester);
  });
}
