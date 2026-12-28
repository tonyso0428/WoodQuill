import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/wood_tokens.dart';
import '../../services/app_update_service.dart';

/// Displays the clean warm-styled in-app update & download dialog.
Future<void> showAppUpdateDialog(BuildContext context) async {
  await showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (_) => const _AppUpdateDialog(),
  );
}

class _AppUpdateDialog extends ConsumerStatefulWidget {
  const _AppUpdateDialog();

  @override
  ConsumerState<_AppUpdateDialog> createState() => _AppUpdateDialogState();
}

class _AppUpdateDialogState extends ConsumerState<_AppUpdateDialog>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(appUpdateProvider.notifier).resumeAfterPermissionSettings();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appUpdateProvider);
    final notifier = ref.read(appUpdateProvider.notifier);
    final theme = Theme.of(context);
    final manifest = state.manifest;
    final asset = manifest?.pickAssetForAbis(state.installedVersion.supportedAbis);

    return AlertDialog(
      title: Row(
        children: [
          const Icon(
            Icons.system_update_alt_rounded,
            color: WoodTokens.accentTerracotta,
            size: 22,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              manifest != null ? '发现新版本 v${manifest.versionName}' : '检查更新',
              style: theme.textTheme.titleLarge,
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (manifest != null) ...[
              Text(
                '当前版本 v${state.installedVersion.versionName}'
                '${asset != null && asset.sizeBytes > 0 ? ' · 安装包 ${AppUpdateService.formatBytes(asset.sizeBytes)}' : ''}',
                style: theme.textTheme.bodySmall,
              ),
              if (manifest.changelog.isNotEmpty) ...[
                const SizedBox(height: 12),
                for (final line in manifest.changelog)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('· ', style: TextStyle(fontWeight: FontWeight.w700)),
                        Expanded(
                          child: Text(
                            line,
                            style: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ],

            if (state.phase == UpdatePhase.downloading) ...[
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: state.totalBytes > 0 ? state.progress : null,
                  minHeight: 7,
                  color: WoodTokens.accentTerracotta,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Text(
                    '${(state.progress * 100).round()}% · ${AppUpdateService.formatBytes(state.receivedBytes)} / ${AppUpdateService.formatBytes(state.totalBytes)}',
                    style: theme.textTheme.bodySmall,
                  ),
                  const Spacer(),
                  if (state.speedBytesPerSec > 0)
                    Text(
                      '${(state.speedBytesPerSec / (1024 * 1024)).toStringAsFixed(1)} MB/s',
                      style: theme.textTheme.bodySmall,
                    ),
                ],
              ),
              if (asset != null && asset.urls.length > 1) ...[
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: () {
                      final nextSource =
                          (state.activeSourceIndex + 1) % asset.urls.length;
                      notifier.startDownload(startSourceIndex: nextSource);
                    },
                    child: Text(
                      '切换下载线路（当前线路 ${state.activeSourceIndex + 1}/${asset.urls.length}）',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ),
              ],
            ],

            if (state.phase == UpdatePhase.verifying) ...[
              const SizedBox(height: 14),
              Row(
                children: [
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 10),
                  Text('正在校验安装包完整性…', style: theme.textTheme.bodySmall),
                ],
              ),
            ],

            if (state.phase == UpdatePhase.permissionRequired) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: WoodTokens.accentTerracottaSoft.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '首次在应用内更新需要开启「允许安装未知应用」权限，开启后返回将自动继续覆盖安装（保留全部本地作品）。',
                  style: theme.textTheme.bodySmall?.copyWith(height: 1.45),
                ),
              ),
            ],

            if (state.phase == UpdatePhase.error && state.errorMessage != null) ...[
              const SizedBox(height: 12),
              Text(
                state.errorMessage!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: const Color(0xFFB84A39),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: _buildActions(context, state, notifier),
    );
  }

  List<Widget> _buildActions(
    BuildContext context,
    AppUpdateState state,
    AppUpdateNotifier notifier,
  ) {
    switch (state.phase) {
      case UpdatePhase.downloading:
        return [
          TextButton(
            onPressed: () {
              notifier.cancelDownload();
              Navigator.pop(context);
            },
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: WoodTokens.accentTerracotta,
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              notifier.setRunInBackground(true);
              Navigator.pop(context);
            },
            child: const Text('后台下载'),
          ),
        ];

      case UpdatePhase.verifying:
        return [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('稍后'),
          ),
        ];

      case UpdatePhase.permissionRequired:
        return [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: WoodTokens.accentTerracotta,
              foregroundColor: Colors.white,
            ),
            onPressed: () => AppUpdateService.openInstallPermissionSettings(),
            child: const Text('去开启权限'),
          ),
        ];

      case UpdatePhase.readyToInstall:
        return [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('稍后'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: WoodTokens.accentTerracotta,
              foregroundColor: Colors.white,
            ),
            onPressed: () => notifier.installDownloadedApk(),
            child: const Text('立即覆盖安装'),
          ),
        ];

      case UpdatePhase.error:
        return [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('关闭'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: WoodTokens.accentTerracotta,
              foregroundColor: Colors.white,
            ),
            onPressed: () => notifier.startDownload(),
            child: const Text('重试下载'),
          ),
        ];

      default:
        return [
          TextButton(
            onPressed: () {
              notifier.skipCurrentUpdate();
              Navigator.pop(context);
            },
            child: const Text('忽略此版'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('稍后'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: WoodTokens.accentTerracotta,
              foregroundColor: Colors.white,
            ),
            onPressed: () => notifier.startDownload(),
            child: const Text('立即更新'),
          ),
        ];
    }
  }
}
