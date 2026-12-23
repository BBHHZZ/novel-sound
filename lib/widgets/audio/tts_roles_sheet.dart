part of 'tts_live_control_sheet.dart';

class _RolesSheet extends StatefulWidget {
  const _RolesSheet({
    required this.tts,
    required this.voices,
    required this.draft,
  });
  final SystemTtsPlayback tts;
  final List<SystemTtsVoice> voices;
  final NarrationRoles draft;

  @override
  State<_RolesSheet> createState() => _RolesSheetState();
}

class _RolesSheetState extends State<_RolesSheet> {
  NarrationRoles get script => widget.draft;
  ReaderAiRequestCancellation? _request;
  bool _saving = false;
  String? _message;

  @override
  void dispose() {
    _request?.cancel();
    super.dispose();
  }

  Future<void> _pick(String name) async {
    final choice = await showSystemTtsVoiceSheet(
      context,
      voices: widget.voices,
      selectedVoice: script.voices[name],
    );
    if (!mounted || choice == null) return;
    setState(() {
      if (choice.isEmpty) {
        script.voices.remove(name);
      } else {
        script.voices[name] = choice;
      }
    });
  }

  Future<void> _correct(int i) async {
    var name = script.speaker(i);
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('修改说话人'),
        scrollable: true,
        content: TextFormField(
          initialValue: name,
          autofocus: true,
          maxLength: 20,
          decoration: const InputDecoration(
            labelText: '角色名',
            helperText: '填“旁白”使用原来的朗读音色',
          ),
          onChanged: (value) => name = value.trim(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, ''),
            child: const Text('恢复自动'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, name),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    if (!mounted || result == null) return;
    setState(() {
      if (result.isEmpty) {
        script.manual.remove(i);
      } else {
        script.manual[i] = result;
      }
    });
  }

  Future<void> _identify() async {
    final contexts = script.contexts;
    if (contexts.isEmpty) {
      setState(() => _message = '没有待识别的对话');
      return;
    }
    final confirmed = await confirmArchiveAction(
      context,
      title: '用 AI 识别说话人？',
      message:
          '将本章 ${contexts.length} 句对话及附近短句发送到“人物卡提取”已配置的服务商，可能产生费用。手动修改的句子会保留。',
      destructive: false,
      confirmLabel: '发送并识别',
    );
    if (!confirmed || !mounted) return;
    final request = ReaderAiRequestCancellation();
    setState(() {
      _request = request;
      _message = null;
    });
    try {
      final names = await ReaderAiFeaturesStore.instance.identifySpeakers(
        bookId: script.bookId,
        chapterId: script.chapterId,
        contexts: contexts,
        cancellation: request,
      );
      if (!mounted || request.isCancelled) return;
      script.inferred.addAll(names);
      _message = '识别了 ${names.length} 句，请检查后应用';
    } on AiNetworkException catch (e) {
      _message = e.message;
    } catch (_) {
      _message = '识别失败，可继续手动分配角色';
    } finally {
      if (mounted) setState(() => _request = null);
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await widget.tts.applyRoles(script);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _message = '未能应用，请检查当前章节并重试';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final names = <String>{
      NarrationRoles.fallback,
      for (var i = 0; i < script.lines.length; i++) script.speaker(i),
    }..remove(NarrationRoles.narrator);
    final busy = _request != null || _saving;
    return SafeArea(
      child: FractionallySizedBox(
        heightFactor: .82,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 12, 0),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      '多角色朗读',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 18,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: busy ? null : _save,
                    child: const Text('应用'),
                  ),
                ],
              ),
            ),
            if (_message != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(_message!),
              ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: script.enabled ? script.lines.length + 1 : 1,
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return Column(
                      children: [
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('本书启用'),
                          subtitle: const Text('旁白沿用朗读音色，未分配的人物使用对话音色。'),
                          value: script.enabled,
                          onChanged: busy
                              ? null
                              : (v) => setState(() => script.enabled = v),
                        ),
                        if (script.enabled) ...[
                          if (widget.voices.isEmpty)
                            const Text('引擎没有提供可选音色，请先切换支持多个音色的引擎。'),
                          for (final name in names)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                name == NarrationRoles.fallback ? '默认对话' : name,
                              ),
                              subtitle: Text(
                                widget.voices
                                        .where(
                                          (v) => v.name == script.voices[name],
                                        )
                                        .firstOrNull
                                        ?.displayLabel ??
                                    (name == NarrationRoles.fallback
                                        ? '跟随旁白'
                                        : '跟随默认对话'),
                              ),
                              trailing: const Icon(
                                LucideIcons.chevron_right,
                                size: 16,
                              ),
                              onTap: busy || widget.voices.isEmpty
                                  ? null
                                  : () => _pick(name),
                            ),
                          const Divider(),
                          Row(
                            children: [
                              Expanded(
                                child: Text('本章对话 · ${script.lines.length}'),
                              ),
                              TextButton(
                                onPressed: busy || script.lines.isEmpty
                                    ? null
                                    : _identify,
                                child: Text(
                                  _request == null ? 'AI 识别说话人' : '识别中…',
                                ),
                              ),
                            ],
                          ),
                          if (script.lines.isEmpty) const Text('本章未找到带引号的对话'),
                        ],
                      ],
                    );
                  }
                  final i = index - 1;
                  final line = script.lines[i];
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      script.text.substring(line.start, line.end),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      '${script.speaker(i)}${script.manual.containsKey(i)
                          ? " · 手动"
                          : script.inferred.containsKey(i)
                          ? " · AI"
                          : ""}',
                    ),
                    trailing: const Icon(LucideIcons.pencil, size: 16),
                    onTap: busy ? null : () => _correct(i),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
