import 'package:material_ui/material_ui.dart';

import '../core/model.dart';
import '../platforms/apple/dialogs.dart';
import '../platforms/apple/tokens.dart';
import '../platforms/controls.dart';
import '../platforms/ios/shell.dart' show IosChromeMetrics;
import '../shared/components.dart';
import 'search.dart';
import 'detail.dart';
import 'downloads.dart';
import 'settings.dart';

class FeatureBody extends StatelessWidget {
  const FeatureBody(this.model, {super.key});
  final AppModel model;
  @override
  Widget build(BuildContext c) {
    final m = model;
    final win = windows(c);
    final isMac = appleDesktop(c);
    final isIos = applePhone(c);
    final page = switch (m.tab) {
      1 => const DownloadsPage(),
      2 => const SettingsPage(),
      _ => m.detail ? DetailPage(m) : SearchPage(m),
    };
    if (win) {
      // Width changes affect the inset, not the page's state or data.
      return Builder(
        builder: (context) {
          final pad = pageInset(context);
          return Padding(
            padding: EdgeInsets.fromLTRB(pad, pad, pad, 16),
            child: page,
          );
        },
      );
    }
    if (isMac || isIos) {
      final noticeTop = isMac
          ? AppleSpacing.macContentInset
          : IosChromeMetrics.of(c).topInset + 6;
      return Stack(
        fit: StackFit.expand,
        children: [
          page,
          if (m.message.isNotEmpty)
            Positioned(
              top: noticeTop,
              left: 16,
              right: 16,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: AppleNotice(
                    m.message,
                    error: m.messageError,
                    close: m.dismiss,
                    desktop: isMac,
                  ),
                ),
              ),
            ),
        ],
      );
    }
    final pad = pageInset(c);
    final width = MediaQuery.sizeOf(c).width;
    final isAndroid = !breeze(c);
    double? maxContentWidth;
    if (m.tab == 2) {
      maxContentWidth = isAndroid ? (width >= 840 ? 720 : null) : 680;
    } else if (isAndroid && (m.tab == 1 || width >= 1200)) {
      // Keep download groups mounted when resizing across the desktop breakpoint.
      maxContentWidth = width >= 1200 ? 1040 : double.infinity;
    }
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: pad, vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (m.message.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Notice(m.message, error: m.messageError, close: m.dismiss),
            ),
          Expanded(
            child: maxContentWidth != null
                ? Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: maxContentWidth),
                      child: page,
                    ),
                  )
                : page,
          ),
        ],
      ),
    );
  }
}
