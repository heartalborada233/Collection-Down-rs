import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/model.dart';
import '../../features/body.dart';
import '../../shared/share.dart';
import 'download_controls.dart';

class AndroidShell extends ConsumerWidget {
  const AndroidShell({super.key});
  @override
  Widget build(BuildContext c, WidgetRef ref) {
    final m = ref.watch(appProvider);
    final active = ref.watch(activeProvider);
    final size = MediaQuery.sizeOf(c);
    final width = size.width;
    final useRail = width >= 600;
    // The selected navigation destination already names downloads and settings.
    final hideToolbar = m.tab != 0 && (!useRail || size.height < 480);
    final detail = m.tab == 0 && m.detail;
    final editing =
        m.tab == 0 && !detail && MediaQuery.viewInsetsOf(c).bottom > 0;
    Widget downloadIcon(IconData icon) => Badge.count(
      count: active,
      isLabelVisible: active > 0,
      child: Icon(icon),
    );
    final items = [
      (
        const Icon(Icons.search_outlined),
        const Icon(Icons.search_rounded),
        '搜索',
      ),
      (
        downloadIcon(Icons.download_outlined),
        downloadIcon(Icons.download),
        '下载',
      ),
      (const Icon(Icons.settings_outlined), const Icon(Icons.settings), '设置'),
    ];
    return PopScope(
      canPop: m.tab == 0 && !detail && !m.busy,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (m.busy) {
          m.cancel();
        } else {
          m.back();
        }
      },
      child: Scaffold(
        appBar: editing || hideToolbar
            ? null
            : AppBar(
                toolbarHeight: 48,
                title: Text(
                  m.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                leading: detail ? BackButton(onPressed: m.back) : null,
                actions: [
                  if (m.tab == 0 && !detail)
                    IconButton(
                      onPressed: ref.read(shareProvider).choose,
                      tooltip: '识别二维码',
                      icon: const Icon(Icons.qr_code_scanner),
                    ),
                  if (detail)
                    IconButton(
                      onPressed: m.busy ? null : m.reload,
                      tooltip: '刷新详情',
                      icon: const Icon(Icons.refresh),
                    ),
                ],
              ),
        body: SafeArea(
          top: editing || hideToolbar,
          child: Row(
            children: [
              if (useRail) ...[
                NavigationRail(
                  scrollable: true,
                  extended: width >= 900,
                  selectedIndex: m.tab,
                  onDestinationSelected: m.navigate,
                  labelType: width >= 900
                      ? NavigationRailLabelType.none
                      : NavigationRailLabelType.all,
                  destinations: [
                    for (final item in items)
                      NavigationRailDestination(
                        icon: item.$1,
                        selectedIcon: item.$2,
                        label: Text(item.$3),
                      ),
                  ],
                ),
                const VerticalDivider(width: 1, thickness: 1),
              ],
              Expanded(
                child: MaterialPageEntrance(
                  key: ValueKey((m.tab, detail)),
                  detail: detail,
                  child: FeatureBody(m),
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: useRail || editing
            ? null
            : NavigationBar(
                height: 64,
                selectedIndex: m.tab,
                onDestinationSelected: m.navigate,
                destinations: [
                  for (final item in items)
                    NavigationDestination(
                      icon: item.$1,
                      selectedIcon: item.$2,
                      label: item.$3,
                    ),
                ],
              ),
      ),
    );
  }
}
