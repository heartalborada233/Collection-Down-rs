import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_acrylic/flutter_acrylic.dart' as acrylic;
import 'package:path_provider/path_provider.dart';
import 'package:system_theme/system_theme.dart';
import 'package:dynamic_color/dynamic_color.dart';
import 'package:media_kit/media_kit.dart';

import 'core/bridge/frb_generated.dart';
import 'core/bridge/api.dart' as api;
import 'core/model.dart';
import 'platforms/windows/shell.dart';
import 'platforms/windows/focus_cues.dart';
import 'platforms/windows/scrolling.dart';
import 'platforms/windows/appearance.dart';
import 'platforms/windows/window_frame.dart';
import 'platforms/android/shell.dart';

const brand = Color(0xff1867c5);
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await RustLib.init();
    MediaKit.ensureInitialized();
    final data = Platform.isAndroid
        ? (await platform.invokeMethod<String>('data'))!
        : (await getApplicationSupportDirectory()).path;
    final downloads = Platform.isWindows
        ? (await getDownloadsDirectory())?.path
        : null;
    final settings = await api.initialize(
      data: data,
      downloads: downloads ?? data,
    );
    var appearance = const WindowsAppearance();
    var customFrame = false;
    if (Platform.isWindows) {
      try {
        appearance = await WindowsAppearance.read();
        SystemTheme.fallbackColor = brand;
        await SystemTheme.accentColor.load();
        await acrylic.Window.initialize();
      } catch (e) {
        debugPrint('使用默认窗口背景 · $e');
      }
      try {
        customFrame = await platform.invokeMethod<bool>('enableFrame') ?? false;
      } catch (e) {
        debugPrint('使用系统标题栏 · $e');
      }
    }
    final queue =
        Platform.isAndroid &&
        (await platform.invokeMethod<bool>('initialTab') ?? false);
    runApp(
      ProviderScope(
        overrides: [initialProvider.overrideWithValue(settings)],
        child: CollectionApp(
          desktop: Platform.isWindows,
          appearance: appearance,
          framed: customFrame,
          queue: queue,
          system: true,
        ),
      ),
    );
  } catch (e) {
    runApp(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: SelectableText('Collection Down 启动失败\n${readable(e)}'),
            ),
          ),
        ),
      ),
    );
  }
}

class CollectionApp extends ConsumerStatefulWidget {
  const CollectionApp({
    super.key,
    required this.desktop,
    this.appearance = const WindowsAppearance(),
    this.framed = true,
    this.queue = false,
    this.system = false,
  });
  final bool desktop, queue, system, framed;
  final WindowsAppearance appearance;
  @override
  ConsumerState<CollectionApp> createState() => _CollectionAppState();
}

class _CollectionAppState extends ConsumerState<CollectionApp> {
  final shell = GlobalKey<WindowsShellState>();
  final flags = ValueNotifier<int>(1);
  late WindowsAppearance appearance = widget.appearance;
  (bool, bool)? lastEffect;
  Timer? appearanceUpdate;

  Future<void> refreshAppearance() async {
    try {
      final next = await WindowsAppearance.read();
      await SystemTheme.accentColor.load();
      if (mounted) setState(() => appearance = next);
    } catch (e) {
      debugPrint('系统颜色更新失败 · $e');
    }
  }

  @override
  void initState() {
    super.initState();
    if (!widget.system) return;
    platform.setMethodCallHandler((call) async {
      if (call.method == 'frameState') flags.value = call.arguments as int;
      if (call.method == 'queue') ref.read(appProvider).navigate(1);
      if (call.method == 'dropImage') {
        shell.currentState?.dropImage(call.arguments as String);
      }
      if (call.method == 'requestExit') await shell.currentState?.requestExit();
      if (call.method == 'appearanceChanged') {
        appearanceUpdate?.cancel();
        appearanceUpdate = Timer(
          const Duration(milliseconds: 80),
          refreshAppearance,
        );
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.desktop && widget.framed) {
        unawaited(platform.invokeMethod<void>('frameReady'));
      }
      final m = ref.read(appProvider);
      if (widget.queue) m.navigate(1);
      if (m.settings.warning.isNotEmpty) {
        m.tell(m.settings.warning, failed: true);
      }
      if (Platform.isAndroid) {
        ref.read(tasksProvider.future).then((tasks) {
          if (tasks.any((t) => activeStates.contains(t.state))) {
            m.ensureService();
          }
        });
      }
    });
  }

  @override
  void dispose() {
    appearanceUpdate?.cancel();
    if (widget.system) platform.setMethodCallHandler(null);
    flags.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mode = ThemeMode.values.byName(
      ref.watch(appProvider.select((m) => m.settings.theme)),
    );
    if (widget.system && widget.desktop) {
      ref.listen(activeProvider, (previous, next) {
        if ((previous == null || previous == 0) != (next == 0)) {
          platform.invokeMethod<void>('busy', next > 0);
        }
      });
    }
    const locale = Locale('zh', 'CN');
    if (widget.desktop) {
      final accent = widget.system ? SystemTheme.accentColor.accent : brand;
      final highContrast = appearance.contrast;
      final forcedMode =
          highContrast && appearance.brightness == Brightness.dark
          ? ThemeMode.dark
          : ThemeMode.light;
      final systemAccent = SystemTheme.accentColor;
      final swatch = widget.system && systemAccent.lighter != systemAccent.dark
          ? f.AccentColor.swatch({
              'darkest': systemAccent.darkest,
              'darker': systemAccent.darker,
              'dark': systemAccent.dark,
              'normal': systemAccent.accent,
              'light': systemAccent.light,
              'lighter': systemAccent.lighter,
              'lightest': systemAccent.lightest,
            })
          : WindowsAppearance.defaultAccent;
      return f.FluentApp(
        title: 'Collection Down',
        locale: locale,
        debugShowCheckedModeBanner: false,
        themeMode: highContrast ? forcedMode : mode,
        scrollBehavior: const WindowsScrollBehavior(),
        theme: appearance.theme(Brightness.light, swatch),
        darkTheme: appearance.theme(Brightness.dark, swatch),
        builder: (context, child) {
          final theme = f.FluentTheme.of(context);
          final dark = theme.brightness == Brightness.dark;
          if (widget.system && lastEffect != (dark, appearance.mica)) {
            lastEffect = (dark, appearance.mica);
            unawaited(
              acrylic.Window.setEffect(
                effect: appearance.mica
                    ? acrylic.WindowEffect.mica
                    : acrylic.WindowEffect.disabled,
                dark: dark,
              ).catchError((Object e) => debugPrint('系统窗口背景不可用 · $e')),
            );
          }
          // The shared image and video viewers also use Material controls.
          // Keep their foreground and background in sync with Fluent.
          final r = theme.resources;
          final scheme =
              ColorScheme.fromSeed(
                seedColor: accent,
                brightness: theme.brightness,
              ).copyWith(
                surface: theme.scaffoldBackgroundColor,
                onSurface: r.textFillColorPrimary,
                onSurfaceVariant: r.textFillColorSecondary,
                outlineVariant: r.cardStrokeColorDefault,
                primary: highContrast
                    ? r.textFillColorPrimary
                    : theme.accentColor.defaultBrushFor(theme.brightness),
              );
          return _WindowsMedia(
            appearance: appearance,
            child: Theme(
              data: ThemeData(
                platform: TargetPlatform.windows,
                colorScheme: scheme,
                fontFamily: 'Microsoft YaHei UI',
                visualDensity: VisualDensity.compact,
              ),
              child: WindowsFocusCues(
                child: Material(
                  type: MaterialType.transparency,
                  child: DefaultTextStyle(
                    style: theme.typography.body!,
                    child: widget.framed
                        ? WindowFrame(
                            flags: flags,
                            menu: () => shell.currentState?.menu(),
                            back: () => shell.currentState?.back(),
                            child: child!,
                          )
                        : child!,
                  ),
                ),
              ),
            ),
          );
        },
        home: WindowsShell(
          key: shell,
          system: widget.system,
          framed: widget.framed,
        ),
      );
    }
    Widget mobile(ColorScheme? light, ColorScheme? dark) {
      ThemeData theme(Brightness b, ColorScheme? system) => ThemeData(
        platform: TargetPlatform.android,
        brightness: b,
        colorScheme:
            system ?? ColorScheme.fromSeed(seedColor: brand, brightness: b),
      );
      return MaterialApp(
        title: 'Collection Down',
        locale: locale,
        debugShowCheckedModeBanner: false,
        supportedLocales: const [locale],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: theme(Brightness.light, light),
        darkTheme: theme(Brightness.dark, dark),
        themeMode: mode,
        home: const AndroidShell(),
      );
    }

    return widget.system
        ? DynamicColorBuilder(builder: mobile)
        : mobile(null, null);
  }
}

/// Only the accessibility overrides depend on the complete MediaQuery. Keep
/// the theme, window frame and navigator stable while the window is resizing.
class _WindowsMedia extends StatelessWidget {
  const _WindowsMedia({required this.appearance, required this.child});
  final WindowsAppearance appearance;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(
        highContrast: appearance.contrast || media.highContrast,
        disableAnimations: media.disableAnimations || !appearance.motion,
        textScaler: appearance.textScale > media.textScaler.scale(1)
            ? TextScaler.linear(appearance.textScale)
            : media.textScaler,
      ),
      child: child,
    );
  }
}
