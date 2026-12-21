import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/media_item.dart';
import '../../services/download_manager.dart';
import '../home/home_design.dart';
import '../shelf/shelf_cover_image.dart';

/// Card for one grouped work inside the download management screen.
class DownloadTaskCard extends StatelessWidget {
  const DownloadTaskCard({
    super.key,
    required this.task,
    this.busy = false,
    this.onPause,
    this.onResume,
    this.onCancel,
    this.onRetry,
    this.onOpen,
    this.onDismiss,
  });

  final DownloadTaskItem task;
  final bool busy;
  final VoidCallback? onPause;
  final VoidCallback? onResume;
  final VoidCallback? onCancel;
  final VoidCallback? onRetry;
  final VoidCallback? onOpen;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    final scheme = Theme.of(context).colorScheme;
    final colors = _statusColors(scheme, palette, task.status);
    final metaParts = <String>[
      task.kindLabel,
      if (task.subtitleMeta != null && task.subtitleMeta!.isNotEmpty)
        task.subtitleMeta!,
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
      child: DecoratedBox(
        key: ValueKey('download-task-${task.id}'),
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: task.status == DownloadTaskStatus.failed
                ? colors.accent.withValues(alpha: palette.eink ? 1 : 0.45)
                : palette.line,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _CoverThumb(task: task, palette: palette),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Text(
                                task.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: palette.ink,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            _StatusPill(
                              key: ValueKey('download-task-status-${task.id}'),
                              label: task.statusText,
                              icon: colors.icon,
                              foreground: colors.foreground,
                              background: colors.background,
                              borderColor: colors.border,
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          metaParts.join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: palette.muted),
                        ),
                        const SizedBox(height: 8),
                        _buildProgressSection(context, palette, colors),
                      ],
                    ),
                  ),
                ],
              ),
              if (task.status == DownloadTaskStatus.failed) ...[
                const SizedBox(height: 10),
                _ErrorBanner(
                  key: ValueKey('download-task-error-${task.id}'),
                  message: task.errorMessage ?? '下载失败，请检查网络后重试',
                  palette: palette,
                  accent: colors.accent,
                  background: colors.background,
                ),
              ] else if (task.status == DownloadTaskStatus.paused &&
                  task.errorMessage != null &&
                  task.errorMessage!.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  task.errorMessage!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: palette.muted),
                ),
              ],
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  alignment: WrapAlignment.end,
                  children: _buildActions(palette, colors),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildProgressSection(
    BuildContext context,
    HomePalette palette,
    _TaskStatusColors colors,
  ) {
    final percent = task.percent;
    final showBar =
        task.status != DownloadTaskStatus.completed && task.totalUnits > 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showBar) ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              key: ValueKey('download-task-progress-${task.id}'),
              value: task.progress,
              minHeight: 5,
              backgroundColor: palette.line,
              valueColor: AlwaysStoppedAnimation<Color>(colors.accent),
            ),
          ),
          const SizedBox(height: 6),
        ],
        Row(
          children: [
            if (task.status == DownloadTaskStatus.completed) ...[
              Icon(
                LucideIcons.circle_check,
                size: 14,
                color: colors.foreground,
              ),
              const SizedBox(width: 5),
            ],
            Expanded(
              child: Text(
                task.detailText,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  color: task.status == DownloadTaskStatus.completed
                      ? colors.foreground
                      : palette.muted,
                ),
              ),
            ),
            if (showBar && percent != null) ...[
              const SizedBox(width: 8),
              Text(
                '$percent%',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: colors.foreground,
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  List<Widget> _buildActions(HomePalette palette, _TaskStatusColors colors) {
    final compactStyle = ButtonStyle(
      visualDensity: VisualDensity.compact,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      ),
    );
    return [
      if (task.canPause && onPause != null)
        OutlinedButton.icon(
          key: ValueKey('download-task-pause-${task.id}'),
          style: compactStyle,
          onPressed: busy ? null : onPause,
          icon: const Icon(LucideIcons.pause, size: 14),
          label: const Text('暂停'),
        ),
      if (task.canResume && onResume != null)
        FilledButton.tonalIcon(
          key: ValueKey('download-task-resume-${task.id}'),
          style: compactStyle,
          onPressed: busy ? null : onResume,
          icon: const Icon(LucideIcons.play, size: 14),
          label: const Text('继续'),
        ),
      if (task.canRetry && onRetry != null)
        FilledButton.tonalIcon(
          key: ValueKey('download-task-retry-${task.id}'),
          style: compactStyle,
          onPressed: busy ? null : onRetry,
          icon: const Icon(LucideIcons.rotate_cw, size: 14),
          label: Text(task.retryLabel),
        ),
      if (task.status == DownloadTaskStatus.completed && onOpen != null)
        FilledButton.tonalIcon(
          key: ValueKey('download-task-open-${task.id}'),
          style: compactStyle,
          onPressed: busy ? null : onOpen,
          icon: const Icon(LucideIcons.book_open, size: 14),
          label: const Text('打开'),
        ),
      if (task.canCancel && onCancel != null)
        TextButton.icon(
          key: ValueKey('download-task-cancel-${task.id}'),
          style: compactStyle,
          onPressed: busy ? null : onCancel,
          icon: const Icon(LucideIcons.x, size: 14),
          label: const Text('取消'),
        ),
      if (task.canDismiss && onDismiss != null)
        TextButton(
          key: ValueKey('download-task-dismiss-${task.id}'),
          style: compactStyle,
          onPressed: busy ? null : onDismiss,
          child: Text(task.status == DownloadTaskStatus.failed ? '移除' : '清除'),
        ),
    ];
  }
}

class _CoverThumb extends StatelessWidget {
  const _CoverThumb({required this.task, required this.palette});

  final DownloadTaskItem task;
  final HomePalette palette;

  @override
  Widget build(BuildContext context) {
    if (task.cover.isNotEmpty) {
      return ShelfCoverImage(
        item: MediaItem(
          id: task.id,
          title: task.title,
          cover: task.cover,
          author: '',
          badge: '',
          ep: '',
          kind: task.kind,
        ),
        width: 40,
        height: 54,
        radius: 6,
      );
    }
    final icon = switch (task.kind) {
      'manga' => LucideIcons.book_image,
      'audio' => LucideIcons.headphones,
      'video' || 'manju' => LucideIcons.clapperboard,
      _ => LucideIcons.book_open,
    };
    return Container(
      width: 40,
      height: 54,
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: palette.line),
      ),
      alignment: Alignment.center,
      child: Icon(icon, size: 18, color: palette.muted),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({
    super.key,
    required this.label,
    required this.icon,
    required this.foreground,
    required this.background,
    required this.borderColor,
  });

  final String label;
  final IconData icon;
  final Color foreground;
  final Color background;
  final Color borderColor;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(999),
      border: Border.all(color: borderColor),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 12, color: foreground),
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: foreground,
          ),
        ),
      ],
    ),
  );
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({
    super.key,
    required this.message,
    required this.palette,
    required this.accent,
    required this.background,
  });

  final String message;
  final HomePalette palette;
  final Color accent;
  final Color background;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(8),
      border: Border.all(
        color: accent.withValues(alpha: palette.eink ? 1 : 0.35),
      ),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(LucideIcons.circle_alert, size: 15, color: accent),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            '失败原因：$message',
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, height: 1.4, color: accent),
          ),
        ),
      ],
    ),
  );
}

class _TaskStatusColors {
  const _TaskStatusColors({
    required this.icon,
    required this.accent,
    required this.foreground,
    required this.background,
    required this.border,
  });

  final IconData icon;
  final Color accent;
  final Color foreground;
  final Color background;
  final Color border;
}

_TaskStatusColors _statusColors(
  ColorScheme scheme,
  HomePalette palette,
  DownloadTaskStatus status,
) {
  if (palette.eink) {
    final icon = switch (status) {
      DownloadTaskStatus.waiting => LucideIcons.clock,
      DownloadTaskStatus.downloading => LucideIcons.download,
      DownloadTaskStatus.paused => LucideIcons.pause,
      DownloadTaskStatus.completed => LucideIcons.circle_check,
      DownloadTaskStatus.failed => LucideIcons.circle_alert,
    };
    return _TaskStatusColors(
      icon: icon,
      accent: Colors.black,
      foreground: Colors.black,
      background: Colors.white,
      border: Colors.black,
    );
  }
  final dark = scheme.brightness == Brightness.dark;
  return switch (status) {
    DownloadTaskStatus.downloading => _TaskStatusColors(
      icon: LucideIcons.download,
      accent: scheme.primary,
      foreground: scheme.primary,
      background: scheme.primary.withValues(alpha: 0.12),
      border: scheme.primary.withValues(alpha: 0.25),
    ),
    DownloadTaskStatus.waiting => _TaskStatusColors(
      icon: LucideIcons.clock,
      accent: scheme.secondary,
      foreground: palette.muted,
      background: palette.surface,
      border: palette.line,
    ),
    DownloadTaskStatus.paused => _TaskStatusColors(
      icon: LucideIcons.pause,
      accent: dark ? const Color(0xFFFBBF24) : const Color(0xFFD97706),
      foreground: dark ? const Color(0xFFFBBF24) : const Color(0xFFB45309),
      background: const Color(0xFFD97706).withValues(alpha: dark ? 0.18 : 0.12),
      border: const Color(0xFFD97706).withValues(alpha: dark ? 0.40 : 0.28),
    ),
    DownloadTaskStatus.completed => _TaskStatusColors(
      icon: LucideIcons.circle_check,
      accent: dark ? const Color(0xFF4ADE80) : const Color(0xFF15803D),
      foreground: dark ? const Color(0xFF4ADE80) : const Color(0xFF15803D),
      background: const Color(0xFF16A34A).withValues(alpha: dark ? 0.18 : 0.12),
      border: const Color(0xFF16A34A).withValues(alpha: dark ? 0.40 : 0.28),
    ),
    DownloadTaskStatus.failed => _TaskStatusColors(
      icon: LucideIcons.circle_alert,
      accent: scheme.error,
      foreground: scheme.error,
      background: scheme.error.withValues(alpha: dark ? 0.18 : 0.10),
      border: scheme.error.withValues(alpha: dark ? 0.42 : 0.30),
    ),
  };
}
