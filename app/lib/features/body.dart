import 'package:material_ui/material_ui.dart';

import '../core/model.dart';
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
    final pad = pageInset(c);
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
          Expanded(child: page),
        ],
      ),
    );
  }
}
