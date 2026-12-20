import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/model.dart';
import '../../features/body.dart';

class AndroidShell extends ConsumerWidget {
  const AndroidShell({super.key});
  @override
  Widget build(BuildContext c, WidgetRef ref) {
    final m = ref.watch(appProvider);
    final active = ref.watch(activeProvider);
    final width = MediaQuery.sizeOf(c).width;
    final detail = m.tab == 0 && m.detail;
    final editing =
        m.tab == 0 && !detail && MediaQuery.viewInsetsOf(c).bottom > 0;
    Widget downloadIcon() => Badge.count(
      count: active,
      isLabelVisible: active > 0,
      child: const Icon(Icons.download_outlined),
    );
    final items = [
      (const Icon(Icons.search_rounded), '搜索'),
      (downloadIcon(), '下载'),
      (const Icon(Icons.settings_outlined), '设置'),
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
        appBar: editing
            ? null
            : AppBar(
                title: Text(
                  m.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                leading: detail ? BackButton(onPressed: m.back) : null,
                actions: detail
                    ? [
                        IconButton(
                          onPressed: m.busy ? null : m.reload,
                          tooltip: '刷新详情',
                          icon: const Icon(Icons.refresh),
                        ),
                      ]
                    : null,
              ),
        body: SafeArea(
          top: editing,
          child: Row(
            children: [
              if (width >= 600)
                NavigationRail(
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
                        label: Text(item.$2),
                      ),
                  ],
                ),
              Expanded(child: FeatureBody(m)),
            ],
          ),
        ),
        bottomNavigationBar: width >= 600 || editing
            ? null
            : NavigationBar(
                selectedIndex: m.tab,
                onDestinationSelected: m.navigate,
                destinations: [
                  for (final item in items)
                    NavigationDestination(icon: item.$1, label: item.$2),
                ],
              ),
      ),
    );
  }
}
