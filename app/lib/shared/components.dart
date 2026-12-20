import '../platforms/android/download_controls.dart';
import '../platforms/apple/dialogs.dart';
import '../platforms/controls.dart';
import '../platforms/linux/theme.dart';
import '../platforms/windows/controls.dart' show WindowsProgressBar;

import 'package:cupertino_ui/cupertino_ui.dart' as cu;
import 'package:macos_ui/macos_ui.dart' as mac;
import 'package:material_ui/material_ui.dart';
import 'package:fluent_ui/fluent_ui.dart' as f;

import '../platforms/windows/dialog.dart';
import '../core/model.dart' show SearchHit;
import 'thumbnail.dart';

bool windows(BuildContext context) =>
    Theme.of(context).platform == TargetPlatform.windows;
double pageInset(BuildContext context) =>
    windows(context) && MediaQuery.sizeOf(context).width >= 760 ? 32 : 16;
ColorScheme palette(BuildContext context) => Theme.of(context).colorScheme;

Widget action(
  BuildContext c,
  String text,
  VoidCallback? onTap, {
  bool primary = false,
  IconData? icon,
}) {
  final label = Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (icon != null) ...[
        Icon(icon, size: windows(c) ? 15 : 19),
        const SizedBox(width: 8),
      ],
      Flexible(child: Text(text, overflow: TextOverflow.ellipsis)),
    ],
  );
  if (windows(c)) {
    final body = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
      child: label,
    );
    return primary
        ? f.FilledButton(onPressed: onTap, child: body)
        : f.Button(onPressed: onTap, child: body);
  }
  if (applePhone(c)) {
    return primary
        ? cu.CupertinoButton.filled(
            onPressed: onTap,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: label,
          )
        : cu.CupertinoButton(
            onPressed: onTap,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: label,
          );
  }
  if (appleDesktop(c)) {
    return mac.PushButton(
      controlSize: mac.ControlSize.regular,
      secondary: !primary,
      onPressed: onTap,
      child: label,
    );
  }
  if (breeze(c) && !primary) {
    return OutlinedButton(onPressed: onTap, child: label);
  }
  return primary
      ? FilledButton(onPressed: onTap, child: label)
      : TextButton(onPressed: onTap, child: label);
}

Widget tool(
  BuildContext c,
  String label,
  IconData icon,
  VoidCallback? tap, {
  IconData? win,
}) {
  if (windows(c)) {
    return f.Tooltip(
      message: label,
      child: f.IconButton(
        onPressed: tap,
        icon: Padding(
          padding: const EdgeInsets.all(4),
          child: Icon(
            win ?? icon,
            size: win == null ? 19 : 15,
            semanticLabel: label,
          ),
        ),
      ),
    );
  }
  if (appleDesktop(c)) {
    return Tooltip(
      message: label,
      child: mac.MacosIconButton(icon: Icon(icon, size: 16), onPressed: tap),
    );
  }
  if (applePhone(c)) {
    return cu.CupertinoButton(
      padding: EdgeInsets.zero,
      onPressed: tap,
      child: Icon(icon, size: 21, semanticLabel: label),
    );
  }
  if (breeze(c)) {
    return BreezeToolButton(icon: icon, tooltip: label, onPressed: tap);
  }
  return IconButton(tooltip: label, onPressed: tap, icon: Icon(icon));
}

Widget mark(BuildContext c, bool? value, VoidCallback? tap) {
  if (windows(c)) {
    return f.Checkbox(
      checked: value,
      onChanged: tap == null ? null : (_) => tap(),
    );
  }
  if (appleDesktop(c)) {
    return mac.MacosCheckbox(
      value: value,
      onChanged: tap == null ? null : (_) => tap(),
    );
  }
  if (applePhone(c)) {
    return cu.CupertinoCheckbox(
      tristate: true,
      value: value,
      onChanged: tap == null ? null : (_) => tap(),
    );
  }
  return Checkbox(
    tristate: true,
    value: value,
    onChanged: tap == null ? null : (_) => tap(),
  );
}

Widget spinner(BuildContext c, [double size = 26]) => SizedBox.square(
  dimension: size,
  child: windows(c)
      ? const f.ProgressRing(strokeWidth: 2.5)
      : applePhone(c) || appleDesktop(c)
      ? const cu.CupertinoActivityIndicator()
      : const CircularProgressIndicator(strokeWidth: 2.5),
);

Widget meter(BuildContext c, double? fraction) {
  if (windows(c)) {
    return WindowsProgressBar(value: fraction);
  }
  if (applePhone(c) || appleDesktop(c)) {
    return AppleProgressBar(value: fraction);
  }
  if (breeze(c)) {
    return BreezeProgressBar(value: fraction);
  }
  return MaterialProgressBar(value: fraction);
}

class Notice extends StatelessWidget {
  const Notice(
    this.text, {
    super.key,
    this.error = false,
    this.close,
    this.retry,
  });
  final String text;
  final bool error;
  final VoidCallback? close, retry;
  @override
  Widget build(BuildContext context) {
    final s = palette(context);
    if (windows(context)) {
      return Semantics(
        liveRegion: true,
        child: f.InfoBar(
          severity: error ? f.InfoBarSeverity.error : f.InfoBarSeverity.success,
          title: Text(text, maxLines: 4, overflow: TextOverflow.ellipsis),
          action: retry == null
              ? null
              : f.Button(onPressed: retry, child: const Text('重试')),
          onClose: close,
        ),
      );
    }
    if (applePhone(context) || appleDesktop(context)) {
      return AppleNotice(
        text,
        error: error,
        close: close,
        retry: retry,
        desktop: appleDesktop(context),
      );
    }
    if (breeze(context)) {
      return BreezeInlineMessage(
        text,
        error: error,
        close: close,
        retry: retry,
      );
    }
    return Container(
      padding: const EdgeInsets.only(left: 14, right: 6, top: 6, bottom: 6),
      decoration: BoxDecoration(
        color: error ? s.errorContainer : s.secondaryContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(
            error ? Icons.error_outline : Icons.check_circle_outline,
            size: 18,
            color: error ? s.onErrorContainer : s.onSecondaryContainer,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: error ? s.onErrorContainer : s.onSecondaryContainer,
              ),
            ),
          ),
          if (retry != null)
            TextButton(onPressed: retry, child: const Text('重试')),
          if (close != null) tool(context, '关闭', Icons.close, close),
        ],
      ),
    );
  }
}

class EmptyView extends StatelessWidget {
  const EmptyView(
    this.icon,
    this.title,
    this.caption, {
    super.key,
    this.control,
  });
  final IconData icon;
  final String title, caption;
  final Widget? control;
  @override
  Widget build(BuildContext context) {
    if (applePhone(context) || appleDesktop(context)) {
      return AppleEmptyView(
        icon: icon,
        title: title,
        caption: caption,
        control: control,
        desktop: appleDesktop(context),
      );
    }
    final s = palette(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (adaptive(context))
              Icon(
                icon,
                size: applePhone(context) ? 52 : 40,
                color: s.onSurfaceVariant,
              )
            else
              Container(
                padding: const EdgeInsets.all(19),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: s.primary.withValues(alpha: .09),
                ),
                child: Icon(icon, color: s.primary, size: 32),
              ),
            const SizedBox(height: 18),
            Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 18),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              caption,
              textAlign: TextAlign.center,
              style: TextStyle(color: s.onSurfaceVariant),
            ),
            if (control != null) ...[const SizedBox(height: 16), control!],
          ],
        ),
      ),
    );
  }
}

class Cover extends StatefulWidget {
  const Cover(
    this.url, {
    super.key,
    this.fit = BoxFit.cover,
    this.onAspectRatio,
    this.icon = Icons.style_outlined,
  }) : result = null,
       correction = 0;

  Cover.result(
    SearchHit hit, {
    super.key,
    this.correction = 0,
    this.icon = Icons.style_outlined,
  }) : result = hit,
       url = hit.cover,
       fit = BoxFit.cover,
       onAspectRatio = null;

  final SearchHit? result;
  final double correction;
  final String url;
  final BoxFit fit;
  final ValueChanged<double>? onAspectRatio;
  final IconData icon;
  @override
  State<Cover> createState() => _CoverState();
}

class _CoverState extends State<Cover> {
  // Tie measured ratios to the search results, not to the lifetime of
  // recycled tiles or an ever-growing global URL cache.
  static final _ratios = Expando<double>('cover ratios');

  void rememberRatio(double value) {
    final hit = widget.result;
    if (hit == null) return;
    final ratio = value.clamp(2 / 3, 2.0);
    if (_ratios[hit] != ratio) setState(() => _ratios[hit] = ratio);
  }

  @override
  Widget build(BuildContext c) {
    final hit = widget.result;
    final desktop = windows(c);
    final primary = palette(c).primary;
    final scale = MediaQuery.devicePixelRatioOf(c);
    // Resize and pane motion change constraints at display frequency. Reuse
    // the decoded image widget until its pixel bucket or placeholder changes.
    (int, bool, bool)? last;
    Widget? content;
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth + widget.correction;
        final pixels = thumbnailWidth(width, scale);
        final small = width < 80;
        final measure = hit != null && !box.hasTightHeight;
        if (last != (pixels, small, measure)) {
          last = (pixels, small, measure);
          final placeholder = Center(
            child: Icon(
              widget.icon,
              color: primary.withValues(alpha: .7),
              size: small ? 21 : 36,
            ),
          );
          content = ColoredBox(
            color: primary.withValues(alpha: .075),
            child: widget.url.isEmpty
                ? placeholder
                : CoverThumbnail(
                    provider: ThumbnailImage(widget.url, pixels),
                    filterQuality: desktop && hit != null
                        ? FilterQuality.low
                        : FilterQuality.high,
                    onAspectRatio: hit == null
                        ? widget.onAspectRatio
                        : box.hasTightHeight
                        ? null
                        : rememberRatio,
                    fit: widget.fit,
                    fadeIn: desktop,
                    placeholder: placeholder,
                  ),
          );
        }
        if (!measure) return content!;
        return SizedBox(
          height: width / (_ratios[hit] ?? (hit.suit ? 1.0 : 25 / 36)),
          child: content,
        );
      },
    );
  }
}

Future<bool> ask(
  BuildContext c,
  String title,
  String explanation, {
  String confirm = '确定',
}) async {
  if (windows(c)) {
    return await showWindowsDialog<bool>(
          context: c,
          builder: (d) => f.ContentDialog(
            title: Text(title),
            constraints: const BoxConstraints(maxWidth: 470),
            content: SingleChildScrollView(child: Text(explanation)),
            actions: [
              f.FilledButton(
                onPressed: () => Navigator.pop(d, true),
                child: Text(confirm),
              ),
              f.Button(
                autofocus: true,
                onPressed: () => Navigator.pop(d, false),
                child: const Text('返回'),
              ),
            ],
          ),
        ) ??
        false;
  }
  if (applePhone(c) || appleDesktop(c)) {
    return showAppleConfirmDialog(
      c,
      title: title,
      message: explanation,
      confirm: confirm,
      destructive: true,
    );
  }
  if (breeze(c)) {
    return showBreezeConfirmDialog(
      c,
      title: title,
      explanation: explanation,
      confirm: confirm,
      cancel: '返回',
      destructive: true,
    );
  }
  return await showDialog<bool>(
        context: c,
        builder: (d) => AlertDialog(
          title: Text(title),
          content: Text(explanation),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(d, false),
              child: const Text('返回'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(d, true),
              child: Text(confirm),
            ),
          ],
        ),
      ) ??
      false;
}
