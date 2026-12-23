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
    unawaited(widget.tts.stopRoleSample());
    super.dispose();
  }

  Future<void> _pick(String name) async {
    final choice = await showSystemTtsVoiceSheet(
      context,
      voices: widget.voices,
      selectedVoice: script.voices[name],
      inheritLabel: name == NarrationRoles.fallback ? '跟随旁白' : '跟随默认对话',
      onSample: (voice) async {
        try {
          await widget.tts.sampleRole(voice);
        } catch (_) {
          if (mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(const SnackBar(content: Text('试听失败，请检查朗读引擎和音色')));
          }
        }
      },
    );
    await widget.tts.stopRoleSample();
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
    final related = script.relatedLines(i);
    var batch = false;
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('修改说话人'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              initialValue: name,
              autofocus: true,
              maxLength: 20,
              decoration: const InputDecoration(
                labelText: '角色名',
                helperText: '填“旁白”使用原来的朗读音色',
              ),
              onChanged: (value) => name = value.trim(),
            ),
            if (related.length > 1)
              StatefulBuilder(
                builder: (context, update) => CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  activeColor: HomePalette.of(context).accentText,
                  value: batch,
                  title: Text('一起修改本章同角色的 ${related.length} 句'),
                  subtitle: const Text('保留其他手动修改'),
                  onChanged: (value) => update(() => batch = value == true),
                ),
              ),
          ],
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
        for (final index in batch ? related : [i]) {
          script.manual[index] = result;
        }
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

  void _setEnabled(bool enabled) => setState(() => script.enabled = enabled);

  Widget _voiceSettings(HomePalette palette, bool busy) {
    final names = script.cast;
    final canPick = !busy && widget.voices.isNotEmpty;
    return SettingsPresentation(
      child: AudioSettingsCard(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SettingsRow(
              icon: LucideIcons.users,
              title: '本书启用',
              subtitle: '角色音色全书通用。旁白沿用朗读音色，未分配的角色使用默认对话音色。',
              enabled: !busy,
              onTap: busy ? null : () => _setEnabled(!script.enabled),
              trailing: SettingsSwitch(
                semanticLabel: '本书启用',
                value: script.enabled,
                onChanged: busy ? null : _setEnabled,
              ),
            ),
            if (script.enabled) ...[
              if (widget.voices.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                  child: Text(
                    '引擎没有提供可选音色，请先切换支持多个音色的引擎。',
                    style: TextStyle(color: palette.muted),
                  ),
                ),
              for (final name in names) ...[
                Divider(
                  height: 1,
                  indent: 48,
                  endIndent: 16,
                  color: palette.line.withValues(
                    alpha: palette.eink ? .9 : .55,
                  ),
                ),
                SettingsRow(
                  icon: name == NarrationRoles.fallback
                      ? LucideIcons.audio_lines
                      : LucideIcons.user,
                  title: name == NarrationRoles.fallback ? '默认对话' : name,
                  subtitle:
                      widget.voices
                          .where((v) => v.name == script.voices[name])
                          .firstOrNull
                          ?.displayLabel ??
                      (name == NarrationRoles.fallback ? '跟随旁白' : '跟随默认对话'),
                  enabled: canPick,
                  onTap: canPick ? () => _pick(name) : null,
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _dialogueHeader(HomePalette palette, bool busy) => Padding(
    padding: const EdgeInsets.only(top: 8, left: 4),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          '本章对话 · ${script.lines.length}',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: palette.ink,
          ),
        ),
        TextButton.icon(
          style: TextButton.styleFrom(foregroundColor: palette.accentText),
          onPressed: busy || script.lines.isEmpty ? null : _identify,
          icon: const Icon(LucideIcons.sparkles, size: 16),
          label: Text(_request == null ? 'AI 识别说话人' : '识别中…'),
        ),
      ],
    ),
  );

  Widget _dialogue(int i, HomePalette palette, bool busy) {
    final line = script.lines[i];
    final typography = Theme.of(context).textTheme;
    final source = script.manual.containsKey(i)
        ? ' · 手动'
        : script.inferred.containsKey(i)
        ? ' · AI'
        : '';
    return Column(
      children: [
        if (i > 0) Divider(height: 1, color: palette.line),
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
          titleTextStyle: typography.bodyLarge?.copyWith(
            fontSize: 15,
            height: 1.4,
            color: palette.ink,
          ),
          subtitleTextStyle: typography.bodyMedium?.copyWith(
            fontSize: 13,
            color: palette.muted,
          ),
          title: Text(
            script.text.substring(line.start, line.end),
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text('${script.speaker(i)}$source'),
          trailing: Icon(LucideIcons.pencil, size: 16, color: palette.muted),
          onTap: busy ? null : () => _correct(i),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    final busy = _request != null || _saving;
    return HomeSheetFrame(
      title: '多角色朗读',
      headerAction: TextButton(
        style: TextButton.styleFrom(foregroundColor: palette.accentText),
        onPressed: busy ? null : _save,
        child: const Text('应用'),
      ),
      body: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_message != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
              child: Text(
                _message!,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: palette.accentText),
              ),
            ),
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
              itemCount: script.enabled ? script.lines.length + 1 : 1,
              itemBuilder: (context, index) {
                if (index > 0) return _dialogue(index - 1, palette, busy);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _voiceSettings(palette, busy),
                    if (script.enabled) ...[
                      _dialogueHeader(palette, busy),
                      if (script.lines.isEmpty)
                        Text(
                          '本章未找到带引号的对话',
                          style: TextStyle(color: palette.muted),
                        ),
                    ],
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
