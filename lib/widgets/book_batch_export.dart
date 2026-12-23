part of 'book_export_dialog.dart';

/// Resolve catalogues one at a time so the queue never retains whole books.
typedef BatchExportBook = ({
  String title,
  Future<BookExportCatalog> Function() loadCatalog,
});

/// Returns false if the user closed setup without starting the batch.
Future<bool> showBatchBookExportFlow(
  BuildContext context, {
  required List<BatchExportBook> books,
  bool preferCached = false,
  int skipped = 0,
  BookExportFlowHooks? hooks,
}) async {
  if (books.isEmpty || (_activeExportNavigator?.mounted ?? false)) return false;
  final navigator = Navigator.of(context, rootNavigator: true);
  _activeExportNavigator = navigator;
  try {
    await ExportDirectoryPreferences.instance.load();
    if (!context.mounted) return false;
    final palette = HomePalette.of(context);
    final config = await showModalBottomSheet<_BookExportConfig>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: homeSheetColor(palette),
      clipBehavior: Clip.antiAlias,
      shape: homeSheetShape(palette, top: 24),
      builder: (_) => _BookExportConfigSheet(
        batchCount: books.length,
        skipped: skipped,
        preferCached: preferCached,
        hooks: hooks,
      ),
    );
    if (config == null || !context.mounted) return false;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          _BatchExportDialog(books: books, config: config, hooks: hooks),
    );
    return true;
  } finally {
    if (identical(_activeExportNavigator, navigator)) {
      _activeExportNavigator = null;
    }
  }
}

class _BatchExportDialog extends StatefulWidget {
  const _BatchExportDialog({
    required this.books,
    required this.config,
    this.hooks,
  });
  final List<BatchExportBook> books;
  final _BookExportConfig config;
  final BookExportFlowHooks? hooks;

  @override
  State<_BatchExportDialog> createState() => _BatchExportDialogState();
}

class _BatchExportDialogState extends State<_BatchExportDialog> {
  final _results = <({String title, bool saved, String detail})>[];
  final _names = <String>{};
  final _stop = Completer<void>();
  BookExportRunner? _runner;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  String _reserveName(String name) {
    final dot = name.lastIndexOf('.');
    var candidate = name;
    for (var n = 2; !_names.add(candidate.toLowerCase()); n++) {
      candidate = '${name.substring(0, dot)} ($n)${name.substring(dot)}';
    }
    return candidate;
  }

  Future<void> _run() async {
    final config = widget.config;
    for (final book in widget.books) {
      if (!mounted || _stop.isCompleted) break;
      try {
        final catalog = await Future.any<BookExportCatalog?>([
          book.loadCatalog(),
          _stop.future.then((_) => null),
        ]);
        if (!mounted || catalog == null || _stop.isCompleted) break;
        final runner = BookExportRunner(
          txtSinkFactory: widget.hooks?.txtSinkFactory,
          epubSinkFactory: widget.hooks?.epubSinkFactory,
          coverLoader: widget.hooks?.coverLoader,
        );
        setState(() => _runner = runner);
        final result = await runner.run(
          catalog: catalog,
          format: config.format,
          range: config.range,
          directory: config.directory,
          txtOptions: config.txtOptions,
          reserveFileName: _reserveName,
        );
        if (!mounted || result.cancelled) break;
        final failed = result.failedChapters.length;
        _results.add((
          title: book.title,
          saved: result.succeeded,
          detail: result.succeeded
              ? '${result.target!.path}${failed > 0 ? '\n$failed 章导出失败' : ''}'
              : result.message,
        ));
      } catch (error) {
        _results.add((
          title: book.title,
          saved: false,
          detail: formatExportFailureReason(error),
        ));
      } finally {
        _runner?.dispose();
        _runner = null;
      }
      if (mounted) setState(() {});
    }
    if (mounted) setState(() => _done = true);
  }

  void _cancel() {
    if (_stop.isCompleted) return;
    _stop.complete();
    _runner?.cancel();
    setState(() {});
  }

  @override
  void dispose() {
    if (!_stop.isCompleted) _stop.complete();
    _runner?.dispose();
    _runner = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final total = widget.books.length;
    final count = _results.length;
    final saved = _results.where((r) => r.saved).length;
    final runner = _runner;
    return PopScope(
      canPop: _done,
      child: AlertDialog(
        title: Text(
          _done
              ? (_stop.isCompleted ? '已停止导出' : '批量导出完成')
              : '批量导出 · ${count + 1}/$total',
        ),
        content: SizedBox(
          width: 380,
          child: _done
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '成功 $saved 本 · 失败 ${count - saved} 本${total > count ? ' · 未完成 ${total - count} 本' : ''}',
                    ),
                    const SizedBox(height: 12),
                    Flexible(
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: count,
                        itemBuilder: (_, i) {
                          final row = _results[i];
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              row.saved
                                  ? Icons.check_circle_outline
                                  : Icons.error_outline,
                            ),
                            title: Text(row.title),
                            subtitle: SelectableText(row.detail),
                          );
                        },
                      ),
                    ),
                  ],
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.books[count].title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 12),
                    if (runner == null)
                      const Text('正在读取目录…')
                    else
                      ValueListenableBuilder<BookExportProgress>(
                        valueListenable: runner,
                        builder: (_, progress, _) => Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            LinearProgressIndicator(
                              value: progress.total == 0
                                  ? null
                                  : progress.fraction,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              progress.writing
                                  ? '正在保存文件…'
                                  : progress.building
                                  ? '正在打包 EPUB…'
                                  : progress.total > 0
                                  ? '已处理 ${progress.completed} / ${progress.total} 章'
                                  : '正在准备导出…',
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
        actions: [
          if (_done)
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('完成'),
            )
          else
            TextButton(
              onPressed: _stop.isCompleted ? null : _cancel,
              child: Text(_stop.isCompleted ? '正在停止…' : '取消批量导出'),
            ),
        ],
      ),
    );
  }
}
