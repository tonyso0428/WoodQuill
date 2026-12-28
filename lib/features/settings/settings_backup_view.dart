import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/wood_tokens.dart';
import '../../core/utils/cjk_word_counter.dart';
import '../../domain/models/entities.dart';
import '../../providers/app_providers.dart';
import '../../services/app_update_service.dart';
import '../../services/backup_service.dart';
import 'app_update_dialog.dart';

class SettingsBackupView extends ConsumerStatefulWidget {
  const SettingsBackupView({super.key});

  @override
  ConsumerState<SettingsBackupView> createState() => _SettingsBackupViewState();
}

class _SettingsBackupViewState extends ConsumerState<SettingsBackupView> {
  final BackupService _backupService = BackupService();
  bool _busy = false;

  Future<void> _openWebDavDialog() async {
    final settings = ref.read(appSettingsProvider);
    final urlCtrl = TextEditingController(text: settings.webdavUrl);
    final userCtrl = TextEditingController(text: settings.webdavUsername);
    final passCtrl = TextEditingController(text: settings.webdavPassword);

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('WebDAV'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: urlCtrl,
                decoration: const InputDecoration(
                  labelText: '服务器地址',
                  hintText: 'https://dav.jianguoyun.com/dav/WoodQuill/',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: userCtrl,
                decoration: const InputDecoration(labelText: '账号'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: passCtrl,
                obscureText: true,
                decoration: const InputDecoration(labelText: '密码'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: WoodTokens.accentTerracotta,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('保存'),
          ),
        ],
      ),
    );

    final u = urlCtrl.text.trim();
    final usr = userCtrl.text.trim();
    final pwd = passCtrl.text.trim();
    urlCtrl.dispose();
    userCtrl.dispose();
    passCtrl.dispose();

    if (ok != true) return;
    await ref.read(appSettingsProvider.notifier).update(
          settings.copyWith(
            webdavUrl: u,
            webdavUsername: usr,
            webdavPassword: pwd,
          ),
        );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已保存')),
      );
    }
  }

  Future<void> _runBusy(Future<void> Function() task, String successMsg) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await task();
      if (mounted && successMsg.isNotEmpty) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(successMsg)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('失败：$e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openArchivedBooksSheet() async {
    final archived =
        await ref.read(repositoryProvider).getBooks(archived: true);
    if (!mounted) return;
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('已归档', style: theme.textTheme.titleLarge),
              const SizedBox(height: 12),
              if (archived.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 28),
                  child: Center(
                    child: Text('暂无内容', style: theme.textTheme.bodySmall),
                  ),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 340),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: archived.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final b = archived[i];
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(b.title),
                        subtitle: Text('${b.totalWordCount} 字'),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TextButton(
                              onPressed: () async {
                                await ref
                                    .read(repositoryProvider)
                                    .setBookArchived(b.id, false);
                                triggerDataRefresh(ref);
                                if (ctx.mounted) Navigator.pop(ctx);
                              },
                              child: const Text('恢复'),
                            ),
                            TextButton(
                              style: TextButton.styleFrom(
                                foregroundColor: const Color(0xFFB84A39),
                              ),
                              onPressed: () async {
                                await ref
                                    .read(repositoryProvider)
                                    .deleteBookPermanently(b.id);
                                triggerDataRefresh(ref);
                                if (ctx.mounted) Navigator.pop(ctx);
                              },
                              child: const Text('删除'),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(appSettingsProvider);
    final books = ref.watch(booksProvider).valueOrNull ?? const <Book>[];
    final totalWords = books.fold<int>(0, (sum, b) => sum + b.totalWordCount);
    final skin = settings.paperSkin;
    final theme = Theme.of(context);
    final cardBg = WoodTokens.cardFor(skin);
    final border = WoodTokens.dividerFor(skin);

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 36),
      children: [
        // Quiet plain-text book & word count line
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: border),
          ),
          child: Row(
            children: [
              Text('作品', style: theme.textTheme.bodySmall),
              const SizedBox(width: 6),
              Text('${books.length} 部', style: theme.textTheme.titleMedium),
              const Spacer(),
              Text('总字数', style: theme.textTheme.bodySmall),
              const SizedBox(width: 6),
              Text(
                CjkWordCounter.formatCompact(totalWords),
                style: theme.textTheme.titleMedium,
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        // 1. Paper Skin
        Text('纸张', style: theme.textTheme.bodySmall),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: border),
          ),
          child: Row(
            children: [
              _SkinOption(
                label: '奶油',
                bg: WoodTokens.paperCream,
                fg: WoodTokens.inkEspresso,
                selected: skin == PaperSkin.cream,
                onTap: () => ref.read(appSettingsProvider.notifier).update(
                      settings.copyWith(paperSkin: PaperSkin.cream),
                    ),
              ),
              const SizedBox(width: 8),
              _SkinOption(
                label: '暖杏',
                bg: WoodTokens.paperApricot,
                fg: WoodTokens.inkEspresso,
                selected: skin == PaperSkin.apricot,
                onTap: () => ref.read(appSettingsProvider.notifier).update(
                      settings.copyWith(paperSkin: PaperSkin.apricot),
                    ),
              ),
              const SizedBox(width: 8),
              _SkinOption(
                label: '夜间',
                bg: WoodTokens.cozyNightBg,
                fg: WoodTokens.cozyNightInk,
                selected: skin == PaperSkin.night,
                onTap: () => ref.read(appSettingsProvider.notifier).update(
                      settings.copyWith(paperSkin: PaperSkin.night),
                    ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        // 2. Writing
        Text('写作', style: theme.textTheme.bodySmall),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: border),
          ),
          child: Column(
            children: [
              SwitchListTile.adaptive(
                activeTrackColor: WoodTokens.accentTerracotta,
                title: const Text('使用直角引号 「」'),
                value: settings.preferCornerQuotes,
                onChanged: (v) => ref.read(appSettingsProvider.notifier).update(
                      settings.copyWith(preferCornerQuotes: v),
                    ),
              ),
              Divider(height: 1, color: border),
              SwitchListTile.adaptive(
                activeTrackColor: WoodTokens.accentTerracotta,
                title: const Text('回车自动缩进'),
                value: settings.autoIndentOnEnter,
                onChanged: (v) => ref.read(appSettingsProvider.notifier).update(
                      settings.copyWith(autoIndentOnEnter: v),
                    ),
              ),
              Divider(height: 1, color: border),
              SwitchListTile.adaptive(
                activeTrackColor: WoodTokens.accentTerracotta,
                title: const Text('字数含标点'),
                value: settings.includePunctuationInWordCount,
                onChanged: (v) => ref.read(appSettingsProvider.notifier).update(
                      settings.copyWith(includePunctuationInWordCount: v),
                    ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        // 3. Backup
        Text('备份', style: theme.textTheme.bodySmall),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: border),
          ),
          child: Column(
            children: [
              ListTile(
                title: const Text('分享备份包'),
                trailing: _busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.chevron_right_rounded, size: 20),
                onTap: () => _runBusy(
                  () => _backupService.exportLocalBackupAndShare(),
                  '',
                ),
              ),
              Divider(height: 1, color: border),
              ListTile(
                title: const Text('保存到本地'),
                trailing: const Icon(Icons.chevron_right_rounded, size: 20),
                onTap: () => _runBusy(
                  () async {
                    final saved = await _backupService.saveLocalBackupToDevice();
                    if (saved == null) return;
                  },
                  '已保存',
                ),
              ),
              Divider(height: 1, color: border),
              ListTile(
                title: const Text('从备份恢复'),
                trailing: const Icon(Icons.chevron_right_rounded, size: 20),
                onTap: () => _runBusy(() async {
                  final restored =
                      await _backupService.pickAndRestoreLocalBackup();
                  if (restored) triggerDataRefresh(ref);
                }, '已恢复'),
              ),
              Divider(height: 1, color: border),
              ListTile(
                title: const Text('WebDAV'),
                subtitle: settings.hasWebDavConfigured
                    ? Text(
                        settings.webdavUrl,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall,
                      )
                    : null,
                trailing: const Icon(Icons.chevron_right_rounded, size: 20),
                onTap: _openWebDavDialog,
              ),
              if (settings.hasWebDavConfigured)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: FilledButton.tonal(
                          onPressed: _busy
                              ? null
                              : () => _runBusy(
                                    () => _backupService.uploadToWebDav(
                                      baseUrl: settings.webdavUrl,
                                      username: settings.webdavUsername,
                                      password: settings.webdavPassword,
                                    ),
                                    '已上传',
                                  ),
                          child: const Text('上传'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _busy
                              ? null
                              : () => _runBusy(
                                    () async {
                                      await _backupService
                                          .downloadAndRestoreFromWebDav(
                                        baseUrl: settings.webdavUrl,
                                        username: settings.webdavUsername,
                                        password: settings.webdavPassword,
                                      );
                                      triggerDataRefresh(ref);
                                    },
                                    '已恢复',
                                  ),
                          child: const Text('拉取'),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        // 4. Other
        Container(
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: border),
          ),
          child: Column(
            children: [
              ListTile(
                title: const Text('已归档作品'),
                trailing: const Icon(Icons.chevron_right_rounded, size: 20),
                onTap: _openArchivedBooksSheet,
              ),
              Divider(height: 1, color: border),
              ListTile(
                title: const Text('版本与更新'),
                subtitle: _buildUpdateSubtitle(ref.watch(appUpdateProvider)),
                trailing: _buildUpdateTrailing(
                  ref.watch(appUpdateProvider),
                  theme,
                ),
                onTap: _handleManualUpdateCheck,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget? _buildUpdateSubtitle(AppUpdateState updateState) {
    if (updateState.phase == UpdatePhase.downloading) {
      return Text('正在下载更新 · ${(updateState.progress * 100).round()}%');
    }
    if (updateState.phase == UpdatePhase.readyToInstall) {
      return const Text('新版本已下载，点击直接覆盖安装');
    }
    if (updateState.hasUpdateAvailable && updateState.manifest != null) {
      return Text('发现新版本 v${updateState.manifest!.versionName}');
    }
    return null;
  }

  Widget _buildUpdateTrailing(AppUpdateState updateState, ThemeData theme) {
    if (updateState.phase == UpdatePhase.checking) {
      return const SizedBox(
        width: 18,
        height: 18,
        child: CircularProgressIndicator(strokeWidth: 2),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (updateState.hasUpdateAvailable)
          Container(
            width: 8,
            height: 8,
            margin: const EdgeInsets.only(right: 8),
            decoration: const BoxDecoration(
              color: WoodTokens.accentTerracotta,
              shape: BoxShape.circle,
            ),
          ),
        Text(
          'v${updateState.installedVersion.versionName}',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(width: 4),
        const Icon(Icons.chevron_right_rounded, size: 18),
      ],
    );
  }

  Future<void> _handleManualUpdateCheck() async {
    final current = ref.read(appUpdateProvider);
    if (current.hasUpdateAvailable) {
      await showAppUpdateDialog(context);
      return;
    }
    final hasNew =
        await ref.read(appUpdateProvider.notifier).checkForUpdates(silent: false);
    if (!mounted) return;
    final after = ref.read(appUpdateProvider);
    if (hasNew) {
      await showAppUpdateDialog(context);
    } else if (after.phase == UpdatePhase.error) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(after.errorMessage ?? '检查更新失败')),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('已是最新版本 v${after.installedVersion.versionName}'),
        ),
      );
    }
  }
}

class _SkinOption extends StatelessWidget {
  const _SkinOption({
    required this.label,
    required this.bg,
    required this.fg,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final Color bg;
  final Color fg;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected
                  ? WoodTokens.accentTerracotta
                  : WoodTokens.woodDivider,
              width: selected ? 2.0 : 1,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: fg,
              fontSize: 13,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}
