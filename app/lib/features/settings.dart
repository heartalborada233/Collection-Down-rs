import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../platforms/windows/settings.dart';

import '../core/bridge/api.dart' as api;
import '../core/model.dart';
import '../shared/components.dart';

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});
  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  late Preferences initial;
  late String directory, tree, theme;
  late int concurrent, connections, retries;
  late bool overwrite;
  bool saving = false;
  String size = '正在计算…';

  @override
  void initState() {
    super.initState();
    initial = ref.read(appProvider).settings;
    restore();
    refreshSize();
  }

  void restore() {
    directory = initial.directory;
    tree = initial.tree;
    theme = initial.theme;
    concurrent = initial.concurrent;
    connections = initial.connections;
    retries = initial.retries;
    overwrite = initial.overwrite;
  }

  Preferences get draft => Preferences(
    directory: directory,
    tree: tree,
    theme: theme,
    concurrent: concurrent,
    connections: connections,
    retries: retries,
    overwrite: overwrite,
    warning: '',
  );
  Future<void> refreshSize({bool clear = false}) async {
    try {
      final count = await api.cacheSize(clear: clear);
      if (mounted) setState(() => size = '${bytes(count)} / 512 MB');
    } catch (_) {
      if (mounted) setState(() => size = '无法读取缓存');
    }
  }

  Future<void> choose() async {
    try {
      final selected = await platform.invokeMethod<String>('pick');
      if (selected != null && mounted) setState(() => tree = selected);
    } catch (e) {
      if (mounted) ref.read(appProvider).tell(readable(e), failed: true);
    }
  }

  Future<void> save() async {
    final m = ref.read(appProvider), value = draft;
    setState(() => saving = true);
    try {
      await m.save(value);
      initial = value;
    } catch (e) {
      m.tell(readable(e), failed: true);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    if (windows(c)) {
      return WindowsSettings(
        cacheSize: size,
        clear: () => refreshSize(clear: true),
      );
    }
    final s = palette(c);
    const themes = {'system': '跟随系统', 'light': '浅色', 'dark': '深色'};
    Widget section(String label, List<Widget> children) => Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 3, bottom: 9),
            child: Text(
              label,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 14,
                color: s.primary,
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              color: s.surfaceContainerLow,

              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              children: [
                for (int i = 0; i < children.length; i++) ...[
                  if (i > 0)
                    Divider(indent: 54, height: 1, color: s.outlineVariant),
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
    }) => LayoutBuilder(
      builder: (c, box) {
        final stack =
            box.maxWidth < 420 &&
            (note != null || MediaQuery.textScalerOf(c).scale(14) > 17);
        return Padding(
          padding: EdgeInsets.symmetric(horizontal: 13, vertical: 12),
          child: Row(
            children: [
              Icon(icon, size: 22, color: s.primary),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: TextStyle(fontSize: 16)),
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
                    if (stack) ...[const SizedBox(height: 5), control],
                  ],
                ),
              ),
              if (!stack) ...[const SizedBox(width: 12), control],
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
        tool(
          c,
          '减少$label',
          Icons.remove,
          value <= min ? null : () => setState(() => onChange(value - 1)),
        ),
        SizedBox(width: 34, child: Text('$value', textAlign: TextAlign.center)),
        tool(
          c,
          '增加$label',
          Icons.add,
          value >= max ? null : () => setState(() => onChange(value + 1)),
        ),
      ],
    );
    void setTheme(String? key) {
      if (key != null) setState(() => theme = key);
    }

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.only(right: 4),
            children: [
              section('外观', [
                setting(
                  Icons.palette_outlined,
                  '应用主题',
                  DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: theme,
                      onChanged: setTheme,
                      items: [
                        for (final e in themes.entries)
                          DropdownMenuItem(value: e.key, child: Text(e.value)),
                      ],
                    ),
                  ),
                ),
              ]),
              section('下载', [
                setting(
                  Icons.folder_outlined,
                  '保存位置',
                  Wrap(
                    children: [
                      action(c, '选择目录', choose),
                      if (tree.isNotEmpty)
                        action(c, '恢复默认', () => setState(() => tree = '')),
                    ],
                  ),
                  note: publicDir(draft, android: true),
                ),
                setting(
                  Icons.file_copy_outlined,
                  '覆盖已有文件',
                  Switch(
                    value: overwrite,
                    onChanged: (v) => setState(() => overwrite = v),
                  ),
                  note: overwrite ? '下载成功后替换目标文件' : '保留并跳过同名文件',
                ),
                setting(
                  Icons.download_outlined,
                  '并发文件数',
                  step('并发文件数', concurrent, 1, 32, (v) => concurrent = v),
                ),
                setting(
                  Icons.link,
                  '单文件连接数',
                  step('连接数', connections, 1, 16, (v) => connections = v),
                ),
                setting(
                  Icons.refresh,
                  '失败重试次数',
                  step('重试次数', retries, 0, 10, (v) => retries = v),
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
                      await refreshSize(clear: true);
                    }
                  }),
                  note: size,
                ),
              ]),
              Text(
                'Collection Down   ·   0.1.0',
                textAlign: TextAlign.center,
                style: TextStyle(color: s.onSurfaceVariant, fontSize: 12),
              ),
              const SizedBox(height: 18),
            ],
          ),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              action(c, '撤销更改', saving ? null : () => setState(restore)),
              const SizedBox(width: 12),
              action(
                c,
                saving ? '保存中…' : '保存设置',
                saving ? null : save,
                primary: true,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
