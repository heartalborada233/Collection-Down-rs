import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show ExternalLibrary;

import 'package:cupertino_ui/cupertino_ui.dart' as cu;
import 'package:material_ui/material_ui.dart';
import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:macos_ui/macos_ui.dart' as mac;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_acrylic/flutter_acrylic.dart' as acrylic;
import 'package:path_provider/path_provider.dart';
import 'package:system_theme/system_theme.dart';
import 'package:dynamic_color/dynamic_color.dart';
import 'package:media_kit/media_kit.dart';

import 'core/bridge/frb_generated.dart';
import 'core/bridge/api.dart' as api;
import 'core/model.dart';
import 'features/update_controller.dart';
import 'features/updates.dart';
import 'platforms/windows/shell.dart';
import 'platforms/windows/playback_check.dart';
import 'platforms/windows/focus_cues.dart';
import 'platforms/windows/scrolling.dart';
import 'platforms/windows/appearance.dart';
import 'platforms/windows/window_frame.dart';
import 'platforms/android/shell.dart';
import 'platforms/ios/shell.dart';
import 'platforms/macos/shell.dart';
import 'platforms/linux/shell.dart';
import 'shared/share.dart';

const brand = Color(0xff1867c5);
TargetPlatform windowsUiTarget(List<String> arguments) {
  var name = const String.fromEnvironment(
    'UI_PLATFORM',
    defaultValue: 'windows',
  );
  for (final arg in arguments) {
    if (arg.startsWith('--ui=')) name = arg.substring(5);
  }
  return switch (name.toLowerCase()) {
    'windows' => TargetPlatform.windows,
    'macos' => TargetPlatform.macOS,
    'ios' || 'ipados' => TargetPlatform.iOS,
    'linux' => TargetPlatform.linux,
    'android' => TargetPlatform.android,
    _ => throw ArgumentError(
      '未知界面 $name，请使用 windows、macos、ios、ipados、linux 或 android',
    ),
  };
}

Future<void> main(List<String> arguments) async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    final uiTarget = Platform.isWindows
        ? windowsUiTarget(arguments)
        : defaultTargetPlatform;
    await RustLib.init(
      externalLibrary: Platform.isIOS || Platform.isMacOS
          ? ExternalLibrary.process(iKnowHowToUseIt: true)
          : Platform.isLinux
          ? ExternalLibrary.open('libcollection_bridge.so')
          : null,
    );
    MediaKit.ensureInitialized();
    if (Platform.isWindows && arguments.contains('--verify-playback')) {
      await checkWindowsPlayback();
    }
    final data = Platform.isAndroid
        ? (await platform.invokeMethod<String>('data'))!
        : (await getApplicationSupportDirectory()).path;
    final downloads = Platform.isIOS
        ? (await getApplicationDocumentsDirectory()).path
        : Platform.isWindows || Platform.isLinux || Platform.isMacOS
        ? (await getDownloadsDirectory())?.path
        : null;
    final settings = await api.initialize(
      data: data,
      downloads: downloads ?? data,
    );
    var appearance = const WindowsAppearance();
    var customFrame = false;
    if (uiTarget == TargetPlatform.windows) {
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
          desktop: uiTarget == TargetPlatform.windows,
          uiTarget: uiTarget,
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
    this.uiTarget,
    this.appearance = const WindowsAppearance(),
    this.framed = true,
    this.queue = false,
    this.system = false,
  });
  final TargetPlatform? uiTarget;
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
        if (Platform.isMacOS) {
          await ref.read(shareProvider).drop(call.arguments as String);
        } else {
          shell.currentState?.dropImage(call.arguments as String);
        }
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
      unawaited(ref.read(updatesProvider).start());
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
        home: UpdateHost(
          child: WindowsShell(
            key: shell,
            system: widget.system,
            framed: widget.framed,
          ),
        ),
      );
    }
    final target =
        widget.uiTarget ??
        (widget.system ? defaultTargetPlatform : TargetPlatform.android);
    Widget mobile(ColorScheme? light, ColorScheme? dark) {
      final isApple =
          target == TargetPlatform.macOS || target == TargetPlatform.iOS;
      ThemeData theme(Brightness b, ColorScheme? system) {
        if (isApple) {
          final isDark = b == Brightness.dark;
          final appleAccent = isDark
              ? const Color(0xFF0A84FF)
              : const Color(0xFF007AFF);
          return ThemeData(
            platform: target,
            brightness: b,
            splashFactory: NoSplash.splashFactory,
            highlightColor: Colors.transparent,
            colorScheme: ColorScheme.fromSeed(
              seedColor: appleAccent,
              brightness: b,
            ).copyWith(primary: appleAccent),
          );
        }
        final scheme =
            system ?? ColorScheme.fromSeed(seedColor: brand, brightness: b);
        if (target == TargetPlatform.linux) {
          return breezeTheme(
            ThemeData(platform: target, brightness: b, colorScheme: scheme),
          );
        }
        return ThemeData(
          useMaterial3: true,
          platform: target,
          brightness: b,
          colorScheme: scheme,
          dividerTheme: DividerThemeData(
            color: scheme.outlineVariant,
            thickness: 1,
          ),
          appBarTheme: AppBarTheme(
            backgroundColor: scheme.surface,
            foregroundColor: scheme.onSurface,
            scrolledUnderElevation: 3,
            surfaceTintColor: scheme.surfaceTint,
          ),
          navigationBarTheme: NavigationBarThemeData(
            backgroundColor: scheme.surfaceContainer,
            indicatorColor: scheme.secondaryContainer,
          ),
          navigationRailTheme: NavigationRailThemeData(
            backgroundColor: scheme.surface,
            indicatorColor: scheme.secondaryContainer,
          ),
          searchBarTheme: SearchBarThemeData(
            elevation: const WidgetStatePropertyAll(0),
            backgroundColor: WidgetStatePropertyAll(
              scheme.surfaceContainerHigh,
            ),
            shape: const WidgetStatePropertyAll(StadiumBorder()),
          ),
          bottomSheetTheme: BottomSheetThemeData(
            backgroundColor: scheme.surfaceContainerLow,
            shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
            ),
            showDragHandle: true,
          ),
          dialogTheme: DialogThemeData(
            backgroundColor: scheme.surfaceContainerHigh,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(28),
            ),
          ),
          cardTheme: CardThemeData(
            color: scheme.surfaceContainerLow,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        );
      }

      return MaterialApp(
        title: 'Collection Down',
        locale: locale,
        debugShowCheckedModeBanner: false,
        supportedLocales: const [locale],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: theme(Brightness.light, light),
        darkTheme: theme(Brightness.dark, dark),
        themeMode: target == TargetPlatform.linux ? ThemeMode.system : mode,
        builder: isApple
            ? (context, child) {
                final b = Theme.of(context).brightness;
                final isDark = b == Brightness.dark;
                final accent = isDark
                    ? const Color(0xFF0A84FF)
                    : const Color(0xFF007AFF);
                Widget content = cu.CupertinoTheme(
                  data: cu.CupertinoThemeData(
                    brightness: b,
                    primaryColor: accent,
                  ),
                  child: child!,
                );
                if (target == TargetPlatform.macOS) {
                  content = mac.MacosTheme(
                    data: isDark
                        ? mac.MacosThemeData.dark().copyWith(
                            primaryColor: accent,
                          )
                        : mac.MacosThemeData.light().copyWith(
                            primaryColor: accent,
                          ),
                    child: content,
                  );
                }
                return content;
              }
            : null,
        home: UpdateHost(
          child: switch (target) {
            TargetPlatform.macOS => MacShell(
              nativeWindow: widget.system && Platform.isMacOS,
            ),
            TargetPlatform.iOS => const AppleMobileShell(),
            TargetPlatform.linux => const BreezeShell(),
            _ => const AndroidShell(),
          },
        ),
      );
    }

    return widget.system && Platform.isAndroid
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
