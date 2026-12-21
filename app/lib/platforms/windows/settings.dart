import 'package:file_selector/file_selector.dart';
import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/model.dart';
import '../../features/update_controller.dart';
import '../../features/updates.dart';
import '../../features/task_actions.dart';
import '../../shared/brand.dart';
import '../../shared/components.dart';
import 'controls.dart';
import 'scrolling.dart';
import 'settings_draft.dart';

class WindowsSettings extends ConsumerStatefulWidget {
  const WindowsSettings({
    super.key,
    required this.cacheSize,
    required this.clear,
  });
  final String cacheSize;
  final Future<void> Function() clear;
  @override
  ConsumerState<WindowsSettings> createState() => _WindowsSettingsState();
}

class _WindowsSettingsState extends ConsumerState<WindowsSettings> {
  final scroll = WindowsScrollController();
  final fields = {
    for (final l in TransferLimit.values) l: FocusNode(debugLabel: l.label),
  };
  static const themes = {'system': '跟随系统', 'light': '浅色', 'dark': '深色'};

  @override
  void dispose() {
    scroll.dispose();
    for (final node in fields.values) {
      node.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    final draft = ref.read(draftProvider);
    await draft.flush();
    if (!mounted) return;
    final first = TransferLimit.values.where(draft.hasError).firstOrNull;
    if (first != null) fields[first]!.requestFocus();
  }

  Future<void> _choose() async {
    final draft = ref.read(draftProvider);
    try {
      final selected = await getDirectoryPath(
        initialDirectory: draft.directory,
      );
      if (mounted && selected != null) draft.update(directory: selected);
    } catch (e) {
      if (mounted) ref.read(appProvider).tell(readable(e), failed: true);
    }
  }

  Future<void> _clear() async {
    if (!await ask(
          context,
          '清理预览缓存？',
          '清理后需要重新加载预览。下载文件和断点会保留。',
          confirm: '清理',
        ) ||
        !mounted) {
      return;
    }
    PaintingBinding.instance.imageCache.clear();
    await widget.clear();
  }

  @override
  Widget build(BuildContext c) {
    final draft = ref.watch(draftProvider);
    final fieldWidth = 80 + c.scaled(80);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): _submit,
      },
      child: Focus(
        autofocus: true,
        skipTraversal: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (draft.failure.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Notice(draft.failure, error: true, retry: _submit),
              ),
            Expanded(
              child: SingleChildScrollView(
                key: const PageStorageKey('settings'),
                controller: scroll,
                child: Align(
                  alignment: AlignmentDirectional.topStart,
                  child: _SettingsWidth(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Heading('设置', level: 1),
                        _Section('外观', [
                          _Setting(
                            f.WindowsIcons.color,
                            '应用主题',
                            c.contrast
                                ? '正在使用 Windows 对比度主题。关闭系统对比度主题后可更改。'
                                : '选择当前窗口的颜色模式。',
                            SizedBox(
                              width: fieldWidth,
                              child: WindowsPicker<String>(
                                label: '应用主题',
                                value: draft.theme,
                                choices: themes,
                                onChanged: c.contrast
                                    ? null
                                    : (s) => draft.update(theme: s),
                              ),
                            ),
                          ),
                        ]),
                        _Section('下载与存储', [
                          _Setting(
                            f.WindowsIcons.folder_open,
                            '保存位置',
                            draft.directory,
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                f.Button(
                                  onPressed: _choose,
                                  child: const Text('选择目录'),
                                ),
                                Command(
                                  '打开目录',
                                  f.WindowsIcons.open_folder_horizontal,
                                  draft.directory.isEmpty
                                      ? null
                                      : () => openWindowsDirectory(
                                          ref.read(appProvider),
                                          draft.directory,
                                        ),
                                  iconOnly: true,
                                ),
                              ],
                            ),
                          ),
                          _Setting(
                            f.WindowsIcons.copy,
                            '覆盖已有文件',
                            draft.overwrite ? '下载完成后，替换同名文件。' : '跳过同名文件，保留原文件。',
                            _OverwriteSwitch(draft),
                          ),
                          _Setting(
                            f.WindowsIcons.delete,
                            '预览缓存',
                            widget.cacheSize,
                            f.Button(
                              onPressed: _clear,
                              child: const Text('清理缓存'),
                            ),
                          ),
                        ]),
                        _Section('传输', [
                          for (final limit in TransferLimit.values)
                            _Setting(
                              switch (limit) {
                                TransferLimit.concurrent =>
                                  f.WindowsIcons.download,
                                TransferLimit.connections =>
                                  f.WindowsIcons.link,
                                TransferLimit.retries => f.WindowsIcons.refresh,
                              },
                              limit.label,
                              switch (limit) {
                                TransferLimit.concurrent => '同时下载 1 到 32 个文件。',
                                TransferLimit.connections =>
                                  '每个文件使用 1 到 16 个连接。',
                                TransferLimit.retries =>
                                  '可重试 0 到 10 次。设为 0 可关闭自动重试。',
                              },
                              SizedBox(
                                width: fieldWidth,
                                child: _LimitInput(
                                  key: ValueKey((draft.revision, limit)),
                                  draft: draft,
                                  limit: limit,
                                  focus: fields[limit]!,
                                ),
                              ),
                              error: draft.hasError(limit)
                                  ? '请输入 ${limit.min} 到 ${limit.max} 之间的整数。'
                                  : null,
                            ),
                        ]),
                        const SizedBox(height: 20),
                        const Heading('关于与更新', level: 3),
                        const SizedBox(height: 8),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                          child: Row(
                            children: [
                              const CustomPaint(
                                size: Size.square(20),
                                painter: WindowsMark(),
                              ),
                              const SizedBox(width: 16),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('Collection Down', style: c.type.body),
                                    const SizedBox(height: 2),
                                    Text('哔哩哔哩收藏集与个性装扮下载工具', style: c.caption),
                                  ],
                                ),
                              ),
                              if (ref.watch(updatesProvider).view
                                  case final version?) ...[
                                const SizedBox(width: 12),
                                Text('v${version.current}', style: c.caption),
                              ],
                            ],
                          ),
                        ),
                        const UpdateSettings(),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// NavigationView switches displayMode before moving the pane. Derive the
/// trailing margin from this frame's layout, including on a rapid reversal.
class _SettingsWidth extends StatelessWidget {
  const _SettingsWidth({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (c, box) {
      final pane = f.NavigationView.dataOf(c).pane!.size!;
      final available =
          MediaQuery.sizeOf(c).width -
          2 * pageInset(c) -
          WindowsScrollBehavior.insetOf(c);
      final travel = pane.openPaneWidth - pane.compactWidth;
      final expandedWidth = available - pane.openPaneWidth;
      final fraction = ((available - box.maxWidth - pane.compactWidth) / travel)
          .clamp(0.0, 1.0);
      final margin = expandedWidth > 1000
          ? (expandedWidth - 1000) * fraction
          : 0.0;
      return SizedBox(width: box.maxWidth - margin, child: child);
    },
  );
}

class _Section extends StatelessWidget {
  const _Section(this.name, this.rows);
  final String name;
  final List<Widget> rows;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SizedBox(height: MediaQuery.sizeOf(context).height < 800 ? 16 : 20),
      Heading(name, level: 3),
      const SizedBox(height: 8),
      for (final (i, row) in rows.indexed) ...[
        if (i != 0) const SizedBox(height: 4),
        Surface(padding: EdgeInsets.zero, radius: 4, child: row),
      ],
    ],
  );
}

class _Setting extends StatelessWidget {
  const _Setting(
    this.icon,
    this.label,
    this.description,
    this.control, {
    this.error,
  });
  final IconData icon;
  final String label, description;
  final Widget control;
  final String? error;

  @override
  Widget build(BuildContext c) => Padding(
    padding: EdgeInsets.symmetric(
      horizontal: 16,
      vertical: MediaQuery.sizeOf(c).height < 800 ? 9 : 12,
    ),
    child: LayoutBuilder(
      builder: (c, box) {
        final stack = box.maxWidth < 148 + c.scaled(275);
        return Row(
          crossAxisAlignment: stack
              ? CrossAxisAlignment.start
              : CrossAxisAlignment.center,
          children: [
            Padding(
              padding: EdgeInsets.only(top: stack ? 4 : 0),
              child: SizedBox(
                width: 20,
                child: Icon(
                  icon,
                  size: 18,
                  color: c.colors.textFillColorPrimary,
                ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: c.type.body),
                  const SizedBox(height: 2),
                  Text(description, style: c.caption),
                  if (stack) ...[const SizedBox(height: 12), control],
                  if (error != null) ...[
                    const SizedBox(height: 6),
                    Announcement(
                      error!,
                      style: TextStyle(color: c.colors.systemFillColorCritical),
                    ),
                  ],
                ],
              ),
            ),
            if (!stack) ...[const SizedBox(width: 20), control],
          ],
        );
      },
    ),
  );
}

class _OverwriteSwitch extends StatelessWidget {
  const _OverwriteSwitch(this.draft);
  final SettingsDraft draft;

  @override
  Widget build(BuildContext c) {
    final checked = draft.overwrite;
    return f.ToggleSwitch(
      semanticLabel: '覆盖已有文件',
      leadingContent: true,
      content: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsetsDirectional.only(end: 2),
          child: Text(checked ? '开' : '关'),
        ),
      ),
      checked: checked,
      onChanged: (v) => draft.update(overwrite: v),
      knobBuilder: (c, states) {
        final down = states.contains(WidgetState.pressed);
        final over = down || states.contains(WidgetState.hovered);
        final style = f.ToggleSwitchTheme.of(c);
        return AnimatedContainer(
          duration: c.duration(c.fluent.fastAnimationDuration),
          curve: c.fluent.animationCurve,
          margin: EdgeInsets.all(over ? 2 : 3),
          width: down
              ? 17
              : over
              ? 14
              : 12,
          height: over ? 14 : 12,
          decoration:
              (checked
                      ? style.checkedKnobDecoration
                      : style.uncheckedKnobDecoration)
                  ?.resolve(states),
        );
      },
    );
  }
}

class _LimitInput extends StatefulWidget {
  const _LimitInput({
    super.key,
    required this.draft,
    required this.limit,
    required this.focus,
  });
  final SettingsDraft draft;
  final TransferLimit limit;
  final FocusNode focus;
  @override
  State<_LimitInput> createState() => _LimitInputState();
}

class _LimitInputState extends State<_LimitInput> {
  // Let NumberBox own the cursor during editing. Replacing its value on every
  // keystroke would move the caret and interfere with text replacement.
  late int? committed = widget.draft.number(widget.limit);
  void commit(int? n) {
    committed = n;
    widget.draft.edit(widget.limit, n?.toString() ?? '', commit: true);
  }

  @override
  Widget build(BuildContext c) => Semantics(
    label: widget.limit.label,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: f.NumberBox<int>(
        focusNode: widget.focus,
        value: committed,
        clearButton: false,
        mode: f.SpinButtonPlacementMode.inline,
        textAlign: TextAlign.start,
        cursorWidth: 1.5,
        cursorColor: c.colors.textFillColorPrimary,
        decoration: inputDecoration(c),
        foregroundDecoration: inputForegroundDecoration(c),
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(3),
        ],
        onChanged: commit,
        onTextChange: (value) => widget.draft.edit(widget.limit, value),
        onEditingComplete: () => widget.focus.unfocus(),
      ),
    ),
  );
}
