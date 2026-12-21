import 'package:cupertino_ui/cupertino_ui.dart' as cu;
import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:macos_ui/macos_ui.dart' as mac;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/bridge/api.dart' as api;
import '../core/model.dart';
import '../platforms/controls.dart';
import '../shared/components.dart';
import 'update_controller.dart';

const _project = 'https://github.com/heartalborada233/Collection-Down-rs';

/// Each settings view supplies its native section and surface.
class UpdateSettings extends ConsumerWidget {
  const UpdateSettings({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.watch(updatesProvider);
    final view = controller.view;
    final release = view?.release;
    final colors = palette(context);
    const links = Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        _Link('GitHub 主页', _project),
        _Link('问题反馈', '$_project/issues'),
        _Link('版本发布', '$_project/releases'),
      ],
    );
    final busy = controller.checking || controller.saving;

    Widget toggle(String title, bool value, ValueChanged<bool> change) {
      final set = busy ? null : change;
      final control = windows(context)
          ? f.ToggleSwitch(checked: value, onChanged: set)
          : appleDesktop(context)
          ? mac.MacosSwitch(value: value, onChanged: set)
          : applePhone(context)
          ? cu.CupertinoSwitch(value: value, onChanged: set)
          : Switch(value: value, onChanged: set);
      return MergeSemantics(
        child: Row(
          children: [
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: set == null ? null : () => set(!value),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(title),
                ),
              ),
            ),
            const SizedBox(width: 8),
            control,
          ],
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: 16,
        vertical: windows(context) ? 0 : 12,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 6,
            children: [
              if (windows(context))
                links
              else
                Text(
                  view == null
                      ? 'Collection Down'
                      : 'Collection Down  ·  v${view.current}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              action(
                context,
                controller.checking ? '正在检查…' : '检查更新',
                busy ? null : () => controller.check(),
              ),
            ],
          ),
          if (controller.error.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(
                controller.error,
                style: TextStyle(color: colors.error),
              ),
            ),
          if (view != null) ...[
            if (release != null)
              Wrap(
                spacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '新版本 v${release.version}',
                    style: TextStyle(
                      color: colors.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  action(
                    context,
                    '查看更新',
                    () => _details(context, controller, release),
                    primary: true,
                  ),
                ],
              )
            else if (controller.error.isEmpty && !controller.checking)
              Text(view.status),
            if (view.lastChecked.isNotEmpty)
              Text(
                '上次成功检查：${view.lastChecked}',
                style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
              ),
            const SizedBox(height: 12),
            toggle(
              '启动时自动检查更新',
              view.automatic,
              (v) => controller.preferences(automatic: v),
            ),
            const SizedBox(height: 8),
            toggle(
              '接收预发布版',
              view.prereleases,
              (v) => controller.preferences(prereleases: v),
            ),
            const SizedBox(height: 4),
            Text(
              '更新渠道：${view.prereleases ? "正式版和预发布版" : "仅正式版"}'
              '${view.automatic ? " · 每天最多自动检查一次" : ""}',
              style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
            ),
          ],
          if (!windows(context)) ...[const SizedBox(height: 12), links],
        ],
      ),
    );
  }
}

class UpdateHost extends ConsumerWidget {
  const UpdateHost({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.watch(updatesProvider);
    ref.listen(appProvider.select((m) => m.tab), (_, tab) {
      if (tab == 2 && controller.view != null) controller.refresh();
    });
    final release = controller.view?.release;
    final otherMessage = ref.watch(
      appProvider.select((m) => m.message.isNotEmpty),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        child,
        if (controller.notice && release != null && !otherMessage)
          SafeArea(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 72),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Material(
                    color: palette(context).surface,
                    elevation: 6,
                    borderRadius: BorderRadius.circular(12),
                    child: SingleChildScrollView(
                      primary: false,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              '发现新版本 v${release.version}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (controller.error.isNotEmpty)
                            Text(controller.error),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 10,
                            runSpacing: 4,
                            children: [
                              action(
                                context,
                                '查看更新',
                                () => _details(context, controller, release),
                                primary: true,
                              ),
                              action(context, '稍后提醒', controller.later),
                              action(
                                context,
                                '跳过此版本',
                                controller.saving
                                    ? null
                                    : () => controller.skip(release.version),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

Future<void> _details(
  BuildContext context,
  UpdateController controller,
  api.ReleaseView release,
) {
  controller.later();
  return _dialog(context, '新版本 v${release.version}', [
    Text('当前版本 v${controller.view!.current}'),
    const SizedBox(height: 16),
    const Text('更新日志', style: TextStyle(fontWeight: FontWeight.w600)),
    const SizedBox(height: 6),
    SelectableText(
      release.notes.trim().isEmpty ? '此版本未提供更新日志。' : release.notes.trim(),
    ),
    const SizedBox(height: 16),
    if (release.downloads.isEmpty) const Text('未找到适合此设备的安装包，请前往发布页查看。'),
    for (final file in release.downloads) ...[
      Text(file.name, style: const TextStyle(fontSize: 13)),
      if (file.name.endsWith('-unsigned.zip')) const Text('此真机包未签名，需自行签名后安装。'),
      const SizedBox(height: 6),
      Align(
        alignment: Alignment.centerLeft,
        child: _Link(
          file.name.endsWith('.AppImage')
              ? '下载 AppImage'
              : file.name.endsWith('.tar.gz')
              ? '下载 tar.gz'
              : '下载安装包',
          file.url,
          primary: true,
        ),
      ),
      const SizedBox(height: 8),
    ],
    Align(
      alignment: Alignment.centerLeft,
      child: _Link('在 GitHub 查看此版本', release.url),
    ),
  ]);
}

class _Link extends StatelessWidget {
  const _Link(this.label, this.url, {this.primary = false});
  final String label, url;
  final bool primary;

  Future<void> _open(BuildContext context) async {
    try {
      if (await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      )) {
        return;
      }
    } catch (_) {
      // A desktop without a browser can still use the full, selectable URL.
    }
    if (!context.mounted) return;
    await _dialog(context, '无法打开浏览器', [
      SelectableText(url),
      const SizedBox(height: 12),
      Builder(
        builder: (c) => action(c, '复制链接', () async {
          try {
            await Clipboard.setData(ClipboardData(text: url));
            if (c.mounted) Navigator.of(c).pop();
          } catch (_) {
            // Keep the selectable URL visible if the clipboard is unavailable.
          }
        }),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) =>
      action(context, label, () => _open(context), primary: primary);
}

Future<void> _dialog(BuildContext context, String title, List<Widget> body) =>
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '关闭',
      pageBuilder: (c, _, _) => SafeArea(
        minimum: const EdgeInsets.all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Material(
              borderRadius: BorderRadius.circular(14),
              color: palette(c).surface,
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 20, 20, 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(title, style: Theme.of(c).textTheme.titleLarge),
                          const SizedBox(height: 8),
                          ...body,
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: action(c, '关闭', () => Navigator.of(c).pop()),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
