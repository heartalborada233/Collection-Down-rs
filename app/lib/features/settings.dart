import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/model.dart';
import '../platforms/controls.dart';
import '../platforms/ios/views.dart' show IosSettingsView;
import '../platforms/linux/theme.dart';
import '../platforms/macos/views.dart' show MacSettingsView;
import '../platforms/windows/settings.dart';
import '../shared/components.dart';
import 'settings_controller.dart';

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});
  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(settingsControllerProvider).refreshCacheSize();
    });
  }

  @override
  Widget build(BuildContext c) {
    if (appleDesktop(c)) return const MacSettingsView();
    if (applePhone(c)) return const IosSettingsView();
    final controller = ref.watch(settingsControllerProvider);
    if (windows(c)) {
      return WindowsSettings(
        cacheSize: controller.cacheSize,
        clear: () => controller.refreshCacheSize(clear: true),
      );
    }
    final settings = controller.value;
    final s = palette(c);
    const themes = {'system': '跟随系统', 'light': '浅色', 'dark': '深色'};
    Widget section(String label, List<Widget> children) => Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 3, bottom: 6),
            child: Text(
              label,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: breeze(c) ? 13.5 : 14,
                color: breeze(c) ? s.onSurface : s.primary,
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              color: breeze(c)
                  ? BreezePalette.of(c).view
                  : s.surfaceContainerLow,
              border: breeze(c)
                  ? Border.all(color: BreezePalette.of(c).border, width: 1)
                  : null,
              borderRadius: BorderRadius.circular(
                breeze(c) ? BreezePalette.controlRadius : 16,
              ),
            ),
            child: Column(
              children: [
                for (int i = 0; i < children.length; i++) ...[
                  if (i > 0)
                    Divider(
                      indent: breeze(c) ? 14 : 49,
                      height: 1,
                      color: s.outlineVariant,
                    ),
                  children[i],
                ],
              ],
            ),
          ),
        ],
      ),
    );
    Widget setting(
      IconData icon,
      String label,
      Widget control, {
      String? note,
      bool preferStack = false,
    }) => LayoutBuilder(
      builder: (c, box) {
        final scale = MediaQuery.textScalerOf(c).scale(14) / 14;
        final stack = box.maxWidth < (preferStack ? 324 : 272) * scale;
        return Padding(
          padding: EdgeInsets.symmetric(
            horizontal: 13,
            vertical: breeze(c) ? 7 : 6,
          ),
          child: Row(
            crossAxisAlignment: stack
                ? CrossAxisAlignment.start
                : CrossAxisAlignment.center,
            children: [
              if (!adaptive(c)) ...[
                Padding(
                  padding: EdgeInsets.only(
                    top: stack ? (scale - 1).clamp(0.0, 2.0) * 11 : 0,
                  ),
                  child: Icon(icon, size: 22, color: s.primary),
                ),
                const SizedBox(width: 14),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: TextStyle(fontSize: breeze(c) ? 14 : 16),
                    ),
                    if (note != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        note,
                        style: TextStyle(
                          fontSize: 13,
                          color: s.onSurfaceVariant,
                        ),
                      ),
                    ],
                    if (stack) ...[
                      const SizedBox(height: 4),
                      Align(alignment: Alignment.centerRight, child: control),
                    ],
                  ],
                ),
              ),
              if (!stack) ...[
                SizedBox(width: box.maxWidth < 304 ? 4 : 8),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: box.maxWidth * (preferStack ? .56 : .48),
                  ),
                  child: control,
                ),
              ],
            ],
          ),
        );
      },
    );
    Widget step(
      String label,
      int value,
      int min,
      int max,
      ValueChanged<int> onChange,
    ) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (breeze(c))
          BreezeToolButton(
            icon: Icons.remove,
            tooltip: '减少$label',
            size: 28,
            iconSize: 16,
            bordered: true,
            onPressed: value <= min ? null : () => onChange(value - 1),
          )
        else
          IconButton.filledTonal(
            tooltip: '减少$label',
            onPressed: value <= min ? null : () => onChange(value - 1),
            icon: const Icon(Icons.remove, size: 18),
          ),
        SizedBox(
          width: MediaQuery.sizeOf(c).width < 360 && !breeze(c) ? 26 : 34,
          child: Text('$value', textAlign: TextAlign.center),
        ),
        if (breeze(c))
          BreezeToolButton(
            icon: Icons.add,
            tooltip: '增加$label',
            size: 28,
            iconSize: 16,
            bordered: true,
            onPressed: value >= max ? null : () => onChange(value + 1),
          )
        else
          IconButton.filledTonal(
            tooltip: '增加$label',
            onPressed: value >= max ? null : () => onChange(value + 1),
            icon: const Icon(Icons.add, size: 18),
          ),
      ],
    );
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        section('外观', [
          setting(
            Icons.palette_outlined,
            '应用主题',
            breeze(c)
                ? const Text('跟随系统')
                : adaptive(c)
                ? SizedBox(
                    width: 190,
                    child: ScopePicker(
                      const ['系统', '浅色', '深色'],
                      themes.keys.toList().indexOf(settings.theme),
                      (i) => controller.setTheme(themes.keys.elementAt(i)),
                    ),
                  )
                : SegmentedButton<String>(
                    showSelectedIcon: false,
                    style: const ButtonStyle(
                      visualDensity: VisualDensity.compact,
                      padding: WidgetStatePropertyAll(
                        EdgeInsets.symmetric(horizontal: 8),
                      ),
                    ),
                    segments: const [
                      ButtonSegment(value: 'system', label: Text('系统')),
                      ButtonSegment(value: 'light', label: Text('浅色')),
                      ButtonSegment(value: 'dark', label: Text('深色')),
                    ],
                    selected: {settings.theme},
                    onSelectionChanged: (values) {
                      if (values.isNotEmpty) controller.setTheme(values.first);
                    },
                  ),
            preferStack: true,
          ),
        ]),
        section('下载', [
          setting(
            Icons.folder_outlined,
            '保存位置',
            Wrap(
              alignment: WrapAlignment.end,
              children: [
                action(c, '选择目录', controller.chooseDirectory),
                if (breeze(c))
                  action(c, '恢复默认', controller.restoreDesktopDirectory)
                else if (settings.tree.isNotEmpty)
                  action(c, '恢复默认', controller.clearTree),
              ],
            ),
            note: publicDir(settings),
          ),
          setting(
            Icons.file_copy_outlined,
            '覆盖已有文件',
            breeze(c)
                ? Checkbox(
                    value: settings.overwrite,
                    onChanged: (v) => controller.setOverwrite(v == true),
                  )
                : Switch(
                    value: settings.overwrite,
                    onChanged: controller.setOverwrite,
                  ),
            note: settings.overwrite ? '下载成功后替换目标文件' : '保留并跳过同名文件',
          ),
          setting(
            Icons.download_outlined,
            '并发文件数',
            step('并发文件数', settings.concurrent, 1, 32, controller.setConcurrent),
          ),
          setting(
            Icons.link,
            '单文件连接数',
            step('连接数', settings.connections, 1, 16, controller.setConnections),
          ),
          setting(
            Icons.refresh,
            '失败重试次数',
            step('重试次数', settings.retries, 0, 10, controller.setRetries),
          ),
        ]),
        section('存储', [
          setting(
            Icons.cleaning_services_outlined,
            '预览缓存',
            action(c, '清理缓存', () async {
              if (await ask(
                c,
                '清理预览缓存？',
                '只移除预览缓存，下载文件和断点会保留。',
                confirm: '清理',
              )) {
                PaintingBinding.instance.imageCache.clear();
                await controller.refreshCacheSize(clear: true);
              }
            }),
            note: controller.cacheSize,
          ),
        ]),
        Text(
          'Collection Down   ·   0.1.0',
          textAlign: TextAlign.center,
          style: TextStyle(color: s.onSurfaceVariant, fontSize: 12),
        ),
        const SizedBox(height: 18),
      ],
    );
  }
}
