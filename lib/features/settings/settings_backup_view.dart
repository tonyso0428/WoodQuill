import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/wood_tokens.dart';
import '../../providers/app_providers.dart';
import '../../services/backup_service.dart';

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
        title: const Text('配置 WebDAV 云盘备份'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '支持坚果云、Nextcloud、群晖 NAS 等标准 WebDAV 服务。仅在你主动点击同步时联网。',
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: urlCtrl,
                decoration: const InputDecoration(
                  labelText: 'WebDAV 目录地址',
                  hintText: 'https://dav.jianguoyun.com/dav/WoodQuill/',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: userCtrl,
                decoration: const InputDecoration(labelText: '账号 / 用户名'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: passCtrl,
                obscureText: true,
                decoration: const InputDecoration(labelText: '应用专用密码'),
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
            child: const Text('保存配置'),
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
        const SnackBar(content: Text('已保存 WebDAV 配置')),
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
            .showSnackBar(SnackBar(content: Text('操作未完成：$e')));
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
              Text('已归档 / 废纸篓作品', style: theme.textTheme.titleLarge),
              const SizedBox(height: 12),
              if (archived.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 28),
                  child: Center(
                    child: Text('暂无已归档作品', style: theme.textTheme.bodySmall),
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
                              child: const Text('放回书架'),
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
                              child: const Text('彻底删除'),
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
    final skin = settings.paperSkin;
    final theme = Theme.of(context);
    final cardBg = WoodTokens.cardFor(skin);
    final border = WoodTokens.dividerFor(skin);

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 36),
      children: [
        // 1. Paper & Cozy Theme
        Text('纸张与外观氛围', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: border),
          ),
          child: Row(
            children: [
              _SkinOption(
                label: '燕麦奶油',
                bg: WoodTokens.paperCream,
                fg: WoodTokens.inkEspresso,
                selected: skin == PaperSkin.cream,
                onTap: () => ref.read(appSettingsProvider.notifier).update(
                      settings.copyWith(paperSkin: PaperSkin.cream),
                    ),
              ),
              const SizedBox(width: 10),
              _SkinOption(
                label: '暖杏手账',
                bg: WoodTokens.paperApricot,
                fg: WoodTokens.inkEspresso,
                selected: skin == PaperSkin.apricot,
                onTap: () => ref.read(appSettingsProvider.notifier).update(
                      settings.copyWith(paperSkin: PaperSkin.apricot),
                    ),
              ),
              const SizedBox(width: 10),
              _SkinOption(
                label: '夜间暖炭',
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

        // 2. Writing Habits
        Text('写作习惯偏好', style: theme.textTheme.titleMedium),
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
                title: const Text('快捷栏优先使用直角引号 「」'),
                subtitle: Text(
                  settings.preferCornerQuotes
                      ? '当前：现代轻小说风格 「」'
                      : '当前：传统中文弯引号 “”',
                  style: theme.textTheme.bodySmall,
                ),
                value: settings.preferCornerQuotes,
                onChanged: (v) => ref.read(appSettingsProvider.notifier).update(
                      settings.copyWith(preferCornerQuotes: v),
                    ),
              ),
              Divider(height: 1, color: border),
              SwitchListTile.adaptive(
                activeTrackColor: WoodTokens.accentTerracotta,
                title: const Text('回车换行自动首行空两格'),
                subtitle: Text('段首自动插入两个全角空格', style: theme.textTheme.bodySmall),
                value: settings.autoIndentOnEnter,
                onChanged: (v) => ref.read(appSettingsProvider.notifier).update(
                      settings.copyWith(autoIndentOnEnter: v),
                    ),
              ),
              Divider(height: 1, color: border),
              SwitchListTile.adaptive(
                activeTrackColor: WoodTokens.accentTerracotta,
                title: const Text('字数统计计入中文标点'),
                subtitle: Text(
                  settings.includePunctuationInWordCount
                      ? '网文平台通用口径（含标点）'
                      : '纯净文字口径（不含标点符号）',
                  style: theme.textTheme.bodySmall,
                ),
                value: settings.includePunctuationInWordCount,
                onChanged: (v) => ref.read(appSettingsProvider.notifier).update(
                      settings.copyWith(includePunctuationInWordCount: v),
                    ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        // 3. Offline Local Backup & Optional WebDAV
        Text('离线数据主权与备份', style: theme.textTheme.titleMedium),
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
                leading: const Icon(Icons.archive_outlined,
                    color: WoodTokens.accentTerracotta),
                title: const Text('打包本地全量备份 (.wqbackup)'),
                subtitle: Text('含全部故事、设定本、封面图片与可读 JSON',
                    style: theme.textTheme.bodySmall),
                trailing: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.chevron_right_rounded),
                onTap: () => _runBusy(
                  () => _backupService.exportLocalBackupAndShare(),
                  '备份包已准备就绪',
                ),
              ),
              Divider(height: 1, color: border),
              ListTile(
                leading: const Icon(Icons.save_alt_rounded,
                    color: WoodTokens.woodOakWarm),
                title: const Text('保存 .wqbackup 到手机本地目录'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => _runBusy(
                  () async {
                    final saved = await _backupService.saveLocalBackupToDevice();
                    if (saved == null) return;
                  },
                  '已保存备份至本地文件夹',
                ),
              ),
              Divider(height: 1, color: border),
              ListTile(
                leading: const Icon(Icons.restore_rounded,
                    color: WoodTokens.statusMatcha),
                title: const Text('从本地 .wqbackup 文件恢复'),
                subtitle: Text('换机恢复全部作品与自定义封面',
                    style: theme.textTheme.bodySmall),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => _runBusy(() async {
                  final restored =
                      await _backupService.pickAndRestoreLocalBackup();
                  if (restored) triggerDataRefresh(ref);
                }, '数据恢复成功！'),
              ),
              Divider(height: 1, color: border),
              ListTile(
                leading: const Icon(Icons.cloud_outlined,
                    color: WoodTokens.statusMistBlue),
                title: const Text('WebDAV 云盘同步配置'),
                subtitle: Text(
                  settings.hasWebDavConfigured
                      ? '已配置：${settings.webdavUrl}'
                      : '可选接入坚果云 / Nextcloud / NAS',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
                trailing: const Icon(Icons.settings_outlined, size: 19),
                onTap: _openWebDavDialog,
              ),
              if (settings.hasWebDavConfigured)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: FilledButton.tonalIcon(
                          onPressed: _busy
                              ? null
                              : () => _runBusy(
                                    () => _backupService.uploadToWebDav(
                                      baseUrl: settings.webdavUrl,
                                      username: settings.webdavUsername,
                                      password: settings.webdavPassword,
                                    ),
                                    '已成功上传备份到 WebDAV 云端',
                                  ),
                          icon: const Icon(Icons.cloud_upload_outlined, size: 18),
                          label: const Text('上传云端'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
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
                                    '已从 WebDAV 恢复最新备份',
                                  ),
                          icon: const Icon(Icons.cloud_download_outlined, size: 18),
                          label: const Text('拉取恢复'),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        // 4. Archive & About
        Container(
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: border),
          ),
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.inventory_2_outlined),
                title: const Text('已归档作品与废纸篓'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: _openArchivedBooksSheet,
              ),
              Divider(height: 1, color: border),
              ListTile(
                leading: const Icon(Icons.edit_rounded, color: WoodTokens.woodOakWarm),
                title: const Text('关于 WoodQuill（木简）'),
                subtitle: Text('v1.0.0 · 现代简约暖木纸感个人创作工坊',
                    style: theme.textTheme.bodySmall),
              ),
            ],
          ),
        ),
      ],
    );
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
          padding: const EdgeInsets.symmetric(vertical: 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected
                  ? WoodTokens.accentTerracotta
                  : WoodTokens.woodDivider,
              width: selected ? 2.2 : 1,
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
