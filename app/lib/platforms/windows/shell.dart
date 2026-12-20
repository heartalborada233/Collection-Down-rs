import 'dart:math' as math;

import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/model.dart';
import '../../features/body.dart';
import '../../shared/components.dart';
import 'controls.dart';
import 'motion.dart';
import 'settings_draft.dart';
import 'share.dart';

class WindowsShell extends ConsumerStatefulWidget {
  const WindowsShell({super.key, this.system = false, this.framed = true});
  final bool system, framed;
  @override
  ConsumerState<WindowsShell> createState() => WindowsShellState();
}

class WindowsShellState extends ConsumerState<WindowsShell> {
  final _nav = GlobalKey<f.NavigationViewState>();
  bool confirming = false, _collapsed = false;

  // Leave enough width for localized settings and the search field beside
  // navigation, instead of compressing the text to keep the pane expanded.
  static double paneWidth(BuildContext c) =>
      (240 + c.scaled(56) - 56).clamp(240.0, 320.0);
  static bool canExpand(BuildContext c) =>
      MediaQuery.sizeOf(c).width >= paneWidth(c) + 128 + c.scaled(640);

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onPaste);
  }

  bool get _canImport {
    final m = ref.read(appProvider);
    return m.tab == 0 && !m.detail && ModalRoute.isCurrentOf(context) == true;
  }

  bool _onPaste(KeyEvent event) {
    final keys = HardwareKeyboard.instance;
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.keyV &&
        keys.isControlPressed &&
        !keys.isAltPressed &&
        !keys.isShiftPressed &&
        _canImport) {
      ref.read(shareProvider).paste();
    }
    // Keep the editable field's standard paste, selection and undo actions.
    return false;
  }

  void dropImage(String file) {
    if (_canImport) ref.read(shareProvider).drop(file);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onPaste);
    super.dispose();
  }

  void menu() {
    if (ModalRoute.isCurrentOf(context) != true) return;
    if (canExpand(context)) {
      setState(() => _collapsed = !_collapsed);
    } else {
      _nav.currentState?.togglePane();
    }
  }

  void back() {
    if (ModalRoute.isCurrentOf(context) != true) {
      Navigator.maybePop(context);
      return;
    }
    final nav = _nav.currentState;
    if (nav != null &&
        nav.isPaneOpen &&
        nav.widget.pane?.displayMode != f.PaneDisplayMode.expanded) {
      nav.closePane();
      return;
    }
    final m = ref.read(appProvider);
    if (m.tab != 0) {
      _go(0);
    } else if (m.detail) {
      m.back();
    } else if (m.busy || m.loadingMore) {
      m.cancel();
    } else {
      m.focus.unfocus();
    }
  }

  Future<bool> _canLeave({bool exit = false}) async {
    final draft = ref.read(draftProvider);
    if (confirming) return false;
    if (draft.dirty && draft.failure.isEmpty) {
      confirming = true;
      try {
        await draft.flush();
      } finally {
        confirming = false;
      }
      if (!mounted) return false;
    }
    final pending = exit && ref.read(activeProvider) != 0;
    if (!draft.dirty && !pending) return true;
    confirming = true;
    try {
      final ok = await ask(
        context,
        exit ? '退出 Collection Down？' : '放弃未保存的设置？',
        [
          if (draft.dirty) '离开后将丢失未保存的设置。',
          if (pending) '下载将暂停，下次启动时可以继续。',
        ].join('\n'),
        confirm: exit ? '退出' : '放弃更改',
      );
      if (!mounted || !ok) return false;
      if (draft.dirty) draft.reset();
      return true;
    } finally {
      confirming = false;
    }
  }

  Future<void> requestExit() async {
    if (await _canLeave(exit: true) && mounted) {
      await platform.invokeMethod<void>('exitConfirmed');
    }
  }

  Future<void> _go(int index, {bool search = false}) async {
    final m = ref.read(appProvider);
    if (index != m.tab && m.tab == 2 && !await _canLeave()) return;
    if (!mounted) return;
    _nav.currentState?.closePane();
    m.navigate(index);
    if (search) {
      if (m.detail) m.back();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || m.tab != 0 || m.detail) return;
        m.focus.requestFocus();
        m.query.selection = TextSelection(
          baseOffset: 0,
          extentOffset: m.query.text.length,
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = ref.watch(appProvider);
    final active = ref.watch(activeProvider);
    if (widget.system) {
      ref.listen(draftProvider.select((d) => d.dirty), (_, dirty) {
        platform.invokeMethod<void>('dirty', dirty);
      });
    }
    final open = canExpand(context) && !_collapsed;
    final minimal = MediaQuery.sizeOf(context).width < 641;
    final display = open
        ? f.PaneDisplayMode.expanded
        : minimal
        ? f.PaneDisplayMode.minimal
        : f.PaneDisplayMode.compact;
    f.PaneItem destination(
      IconData icon,
      String title,
      String shortcut, {
      bool badge = false,
    }) => f.PaneItem(
      body: FeatureBody(m),
      contentBuilder: _paneContent,
      icon: Icon(icon),
      title: f.Tooltip(
        excludeFromSemantics: true,
        message: '$title ($shortcut)',
        child: Text(title),
      ),
      tooltip: '$title ($shortcut)',
      semanticLabel: badge && active > 0 ? '$title，$active 个进行中' : title,
      infoBadge: badge && active > 0
          ? f.InfoBadge(source: Text('$active'))
          : null,
    );
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyM, alt: true): menu,
        const SingleActivator(LogicalKeyboardKey.keyL, control: true): () =>
            _go(0, search: true),
        const SingleActivator(LogicalKeyboardKey.keyJ, control: true): () =>
            _go(1),
        const SingleActivator(LogicalKeyboardKey.comma, control: true): () =>
            _go(2),
        const SingleActivator(LogicalKeyboardKey.f5): () {
          if (!m.busy && m.tab == 0) m.reload();
        },
        const SingleActivator(LogicalKeyboardKey.escape): back,
        const SingleActivator(LogicalKeyboardKey.arrowLeft, alt: true): back,
      },
      child: Focus(
        autofocus: true,
        skipTraversal: true,
        includeSemantics: false,
        child: ColoredBox(
          color: widget.framed
              ? const Color(0x00000000)
              : context.fluent.micaBackgroundColor,
          // NavigationView already draws its scaffold behind paneBodyBuilder.
          // Compositing the layer here keeps the real backdrop visible once.
          child: f.FluentTheme(
            data: context.fluent.copyWith(
              scaffoldBackgroundColor: context.colors.layerFillColorDefault,
              navigationPaneTheme: f.NavigationPaneThemeData(
                // With a zero duration fluent_ui's AnimatedContainer calls
                // NavigationView.setState during build. Finish on the next
                // tick with no visible interpolation when motion is off.
                animationDuration: MediaQuery.disableAnimationsOf(context)
                    ? const Duration(milliseconds: 1)
                    : context.fluent.mediumAnimationDuration,
                animationCurve: WindowsMotion.reposition,
              ),
            ),
            child: f.NavigationView(
              key: _nav,
              pane: f.NavigationPane(
                selected: m.tab,
                onChanged: _go,
                displayMode: display,
                indicator: f.StickyNavigationIndicator(
                  leftPadding: 12,
                  indicatorSize: 3,
                  duration: context.duration(
                    context.fluent.fastAnimationDuration,
                  ),
                  curve: WindowsMotion.reposition,
                ),
                size: f.NavigationPaneSize(
                  compactWidth: 48,
                  openWidth: paneWidth(context),
                  openMinWidth: 240,
                  openMaxWidth: 320,
                ),
                toggleButton: widget.framed ? null : const f.PaneToggleButton(),
                items: [
                  destination(f.WindowsIcons.search, '搜索', 'Ctrl+L'),
                  destination(
                    f.WindowsIcons.download,
                    '下载',
                    'Ctrl+J',
                    badge: true,
                  ),
                ],
                footerItems: [
                  destination(f.WindowsIcons.settings, '设置', 'Ctrl+,'),
                ],
              ),
              // Keep the page's focus and scroll semantics below a stable
              // boundary so switching tabs cannot reparent the entire pane.
              paneBodyBuilder: (_, body) => Semantics(
                container: true,
                child: _Entrance(
                  key: ValueKey((m.tab, m.tab == 0 && m.detail)),
                  drillIn: m.tab == 0 && m.detail,
                  child: body ?? const SizedBox.shrink(),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Keep Fluent's focus, selection, semantics and tooltip handling. The default
/// compact item drops its label and relocates its badge on the first frame,
/// even though the pane is still full width at that point.
Widget _paneContent(BuildContext context, f.PaneItemContentData item) {
  final pane = f.NavigationView.dataOf(context).pane!.size!;
  // PaneItem reserves a 6 px margin on either side of the focus border.
  final rail = pane.compactWidth - 12;
  final height = math.max(40.0, context.scaled(20));
  final style = context.type.body!.copyWith(color: IconTheme.of(context).color);
  return LayoutBuilder(
    builder: (c, box) {
      final progress =
          ((box.maxWidth - rail) / (pane.openPaneWidth - pane.compactWidth))
              .clamp(0.0, 1.0);
      final opacity = const Interval(
        .35,
        .85,
        curve: WindowsMotion.reposition,
      ).transform(progress);
      return SizedBox(
        width: double.infinity,
        height: height,
        child: Stack(
          alignment: AlignmentDirectional.centerStart,
          children: [
            SizedBox(
              width: rail,
              child: Center(child: item.icon),
            ),
            if (opacity > 0)
              PositionedDirectional(
                start: rail + 4,
                end: item.infoBadge == null ? 8 : 40,
                child: Opacity(
                  opacity: opacity,
                  child: DefaultTextStyle(
                    style: style,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.clip,
                    child: item.title!,
                  ),
                ),
              ),
            if (item.infoBadge != null)
              Padding(
                padding: EdgeInsetsDirectional.only(end: 8 * progress),
                child: Align(
                  alignment: AlignmentDirectional(1, progress - 1),
                  child: item.infoBadge,
                ),
              ),
          ],
        ),
      );
    },
  );
}

/// Animate only the new page. The previous page may hold a reference to the
/// same changing search model or text controller.
class _Entrance extends StatelessWidget {
  const _Entrance({super.key, required this.child, required this.drillIn});
  final Widget child;
  final bool drillIn;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: context.fluent.mediumAnimationDuration,
      curve: WindowsMotion.enter,
      child: RepaintBoundary(child: child),
      builder: (_, t, content) => Opacity(
        opacity: t,
        alwaysIncludeSemantics: true,
        child: drillIn
            ? Transform.scale(
                scale: .985 + .015 * t,
                filterQuality: t == 1 ? null : FilterQuality.medium,
                child: content,
              )
            : Transform.translate(
                offset: Offset(0, 8 * (1 - t)),
                child: content,
              ),
      ),
    );
  }
}
