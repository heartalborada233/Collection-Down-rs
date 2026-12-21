import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:material_ui/material_ui.dart';

import '../core/model.dart';
import '../platforms/apple/glass.dart';
import '../platforms/apple/icons.dart';
import '../platforms/controls.dart';
import '../platforms/linux/theme.dart';
import '../platforms/windows/controls.dart' show Command;
import '../shared/components.dart' show windows;
import 'task_groups.dart';

/// A separate action, never replaced by pause/resume for mixed-state groups.
class DownloadGroupRetry extends StatelessWidget {
  const DownloadGroupRetry(this.model, this.group, {super.key});

  final AppModel model;
  final TaskGroup group;

  @override
  Widget build(BuildContext context) {
    const label = '重试';
    void retry() => group.retryFailed(model);
    if (windows(context)) {
      return Command(label, f.WindowsIcons.refresh, retry, iconOnly: true);
    }
    if (breeze(context)) {
      return BreezeToolButton(
        icon: Icons.refresh,
        tooltip: label,
        onPressed: retry,
      );
    }
    final desktop = appleDesktop(context);
    if (desktop || applePhone(context)) {
      return LiquidGlassIconButton(
        icon: AppleIcons.retry,
        tooltip: label,
        size: desktop ? 32 : 44,
        iconSize: desktop ? 15 : 18,
        desktop: desktop,
        onPressed: retry,
      );
    }
    return IconButton.filledTonal(
      tooltip: label,
      onPressed: retry,
      icon: const Icon(Icons.refresh, size: 19),
    );
  }
}
