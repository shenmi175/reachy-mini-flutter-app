import 'package:flutter/material.dart';

import '../../app/app_copy.dart';
import '../../core/config/app_config.dart';
import '../../features/media/media_models.dart';
import '../../shared/theme/console_theme.dart';
import '../../shared/widgets/widgets.dart';
import 'files_controller.dart';

class FilesPage extends StatelessWidget {
  const FilesPage({
    super.key,
    required this.config,
    required this.controller,
    required this.copy,
  });

  final AppConfig config;
  final FilesController controller;
  final AppCopy copy;

  @override
  Widget build(BuildContext context) {
    final state = controller.state;
    final status = normalizeMediaLibraryStatus(state.status);
    final files = normalizeMediaLibraryItems(state.files);
    final colors = context.consoleColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppPanel(
          child: Row(
            children: [
              Icon(Icons.folder_open_rounded, color: colors.accent),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _text(copy, '文件', 'Files'),
                      style: TextStyle(
                        color: colors.text,
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _text(
                        copy,
                        '本地媒体文件与归档管理',
                        'Local media files and archive management',
                      ),
                      style: TextStyle(color: colors.textMuted),
                    ),
                  ],
                ),
              ),
              FilledButton.icon(
                onPressed: state.refreshing
                    ? null
                    : () => controller.refresh(config),
                icon: state.refreshing
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh_rounded),
                label: Text(copy.refresh),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (state.error.isNotEmpty) ...[
          StatusPill(
            icon: Icons.error_outline_rounded,
            label: _text(copy, '文件服务错误', 'File service error'),
            value: state.error,
            tone: StatusTone.bad,
            expanded: true,
          ),
          const SizedBox(height: 16),
        ],
        AppPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StatusPill(
                icon: status.ready
                    ? Icons.check_circle_outline_rounded
                    : Icons.info_outline_rounded,
                label: status.ready
                    ? _text(copy, '媒体库可用', 'Media library ready')
                    : _text(copy, '媒体库未就绪', 'Media library unavailable'),
                value: status.rootPath.isEmpty
                    ? status.detail
                    : status.rootPath,
                tone: status.ready ? StatusTone.good : StatusTone.warn,
                expanded: true,
              ),
              const SizedBox(height: 14),
              if (files.isEmpty)
                EmptyState(
                  icon: Icons.folder_off_outlined,
                  title: _text(copy, '暂无媒体文件', 'No media files'),
                  description: _text(
                    copy,
                    '截图和已完成录像会出现在这里。',
                    'Screenshots and finalized recordings appear here.',
                  ),
                )
              else
                for (final item in files) ...[
                  _FileRow(
                    item: item,
                    busy: state.busyItemId == item.id,
                    onArchive: item.archived
                        ? null
                        : () => _confirmArchive(context, item),
                    onDelete: () => _confirmDelete(context, item),
                  ),
                  if (item != files.last) const Divider(height: 1),
                ],
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _confirmArchive(
    BuildContext context,
    MediaLibraryItem item,
  ) async {
    final confirmed = await _confirm(
      context,
      title: _text(copy, '归档 ${item.name}？', 'Archive ${item.name}?'),
      message: _text(
        copy,
        '归档会移动文件并刷新文件列表。',
        'Archiving moves the file and refreshes this list.',
      ),
      destructive: false,
    );
    if (confirmed) await controller.archive(config, item);
  }

  Future<void> _confirmDelete(
    BuildContext context,
    MediaLibraryItem item,
  ) async {
    final confirmed = await _confirm(
      context,
      title: _text(copy, '删除 ${item.name}？', 'Delete ${item.name}?'),
      message: _text(
        copy,
        '删除后无法恢复。',
        'This file cannot be restored after deletion.',
      ),
      destructive: true,
    );
    if (confirmed) await controller.delete(config, item);
  }
}

class _FileRow extends StatelessWidget {
  const _FileRow({
    required this.item,
    required this.busy,
    required this.onArchive,
    required this.onDelete,
  });

  final MediaLibraryItem item;
  final bool busy;
  final VoidCallback? onArchive;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Icon(
            item.isVideo ? Icons.movie_outlined : Icons.image_outlined,
            color: colors.accent,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  style: TextStyle(
                    color: colors.text,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${item.sizeLabel} · ${item.modifiedLabel} · ${item.relativePath}',
                  style: TextStyle(color: colors.textMuted),
                ),
              ],
            ),
          ),
          if (busy)
            const Padding(
              padding: EdgeInsets.all(12),
              child: SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else ...[
            IconButton(
              onPressed: onArchive,
              tooltip: '归档',
              icon: const Icon(Icons.archive_outlined),
            ),
            IconButton(
              onPressed: onDelete,
              tooltip: '删除',
              icon: const Icon(Icons.delete_outline_rounded),
            ),
          ],
        ],
      ),
    );
  }
}

Future<bool> _confirm(
  BuildContext context, {
  required String title,
  required String message,
  required bool destructive,
}) async {
  return await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              style: destructive
                  ? FilledButton.styleFrom(backgroundColor: Colors.red.shade700)
                  : null,
              onPressed: () => Navigator.pop(context, true),
              child: Text(destructive ? '删除' : '归档'),
            ),
          ],
        ),
      ) ??
      false;
}

String _text(AppCopy copy, String zh, String en) {
  return copy.language == AppLanguage.zh ? zh : en;
}
