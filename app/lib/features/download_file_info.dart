import 'package:flutter/widgets.dart';

import '../core/model.dart';
import 'task_groups.dart';

class DownloadGroupSummary extends StatelessWidget {
  const DownloadGroupSummary({
    super.key,
    required this.group,
    required this.status,
    required this.style,
  });
  final TaskGroup group;
  final Widget status;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final width =
          box.maxWidth * 12 / MediaQuery.textScalerOf(context).scale(12);
      if (width < 94) return status;
      final g = group;
      final fraction = g.fraction;
      final transferring = g.isActive || g.isPaused;
      final parts = [
        if (width >= 420) g.summaryLine else '${g.count} 项',
        if (width >= 136 && transferring && fraction != null)
          '${(fraction * 100).toStringAsFixed(width < 240 ? 0 : 1)}%',
        if (width >= 240 && g.isActive && g.speed > 0) '${bytes(g.speed)}/s',
        if (width >= 136 &&
            g.totalBytes > 0 &&
            (!transferring || width >= 420 || fraction == null))
          transferring
              ? '${bytes(g.writtenBytes)} / ${bytes(g.totalBytes)}'
              : bytes(g.totalBytes),
        if (width >= 520 && g.subtitle.isNotEmpty) g.subtitle,
      ];
      return Row(
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: box.maxWidth * .6),
            child: status,
          ),
          Expanded(
            child: Text(
              ' · ${parts.join(" · ")}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
          ),
        ],
      );
    },
  );
}

/// Keeps the status independent of the path so a long directory cannot hide it.
class DownloadFileInfo extends StatelessWidget {
  const DownloadFileInfo({
    super.key,
    required this.name,
    required this.path,
    required this.task,
    required this.nameStyle,
    required this.pathStyle,
    required this.statusStyle,
  });

  final String name, path;
  final TaskView task;

  String _summary({required bool split}) {
    final t = task;
    final active = activeStates.contains(t.state);
    final transferring = active || t.state == 'paused';
    final state = labels[t.state] ?? t.state;
    final speed = active && t.speed > 0 ? '${bytes(t.speed)}/s' : '';
    var progress = '';
    if (t.frames > 0) {
      progress = '${t.frame}/${t.frames} 帧';
    } else if (t.total > 0) {
      final total = bytes(t.total);
      progress = total;
      if (transferring) {
        final written = bytes(t.written);
        final unit = total.substring(total.lastIndexOf(' '));
        if (split && written.endsWith(unit)) {
          progress =
              '${written.substring(0, written.length - unit.length)}/$total';
        } else {
          progress = split ? '$written/$total' : '$written / $total';
        }
      }
    }
    if (split && transferring) {
      return [
        speed.isEmpty ? state : '$state $speed',
        if (progress.isNotEmpty) progress,
      ].join('\n');
    }
    return [
      state,
      if (progress.isNotEmpty) progress,
      if (speed.isNotEmpty) speed,
    ].join(' · ');
  }

  final TextStyle? nameStyle, pathStyle, statusStyle;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
      final width = box.maxWidth / scale;
      final sideBySide = width >= 216;
      // Reuse the two lines beside the name and path as speed changes.
      final status = _summary(split: sideBySide && width < 480);
      final details = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: nameStyle,
          ),
          if (path.isNotEmpty)
            Text(
              path,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: pathStyle,
            ),
        ],
      );
      final summary = Text(
        status,
        style: statusStyle,
        textAlign: sideBySide ? TextAlign.end : TextAlign.start,
      );
      if (!sideBySide) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [details, summary],
        );
      }
      return Row(
        children: [
          Expanded(child: details),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: box.maxWidth * .55),
            child: summary,
          ),
        ],
      );
    },
  );
}
