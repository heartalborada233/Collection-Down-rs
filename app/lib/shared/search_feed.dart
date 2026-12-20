import 'dart:math' as math;

import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:material_ui/material_ui.dart';

import '../core/model.dart';

import '../platforms/windows/scrolling.dart';
import 'components.dart';

/// One scroll position for the header, lazy results and continuation status.
/// Refresh replaces the result set. Appending never changes the scroll key.
class SearchFeed extends StatefulWidget {
  const SearchFeed(
    this.model, {
    super.key,
    required this.slivers,
    this.withQuery = false,
  });
  final AppModel model;
  final List<Widget> slivers;
  final bool withQuery;

  @override
  State<SearchFeed> createState() => _SearchFeedState();
}

class _SearchFeedState extends State<SearchFeed> {
  AppModel get m => widget.model;
  late final ScrollController scroll = widget.withQuery
      ? WindowsScrollController(
          initialScrollOffset: m.searchOffset,
          keepScrollOffset: false,
        )
      : ScrollController(
          initialScrollOffset: m.searchOffset,
          keepScrollOffset: false,
        );
  late int revision;
  bool queued = false, reset = false, showTop = false;

  @override
  void initState() {
    super.initState();
    revision = m.searchRevision;
    if (widget.withQuery) m.focus.addListener(_onFocus);
    scroll.addListener(() {
      if (m.searchRevision == revision && !reset) {
        m.searchOffset = math.max(0, scroll.offset);
      }
      _schedule();
    });
    _schedule();
  }

  void _onFocus() {
    if (m.focus.hasFocus && scroll.hasClients && scroll.offset > 64) {
      scroll.jumpTo(0);
    }
  }

  @override
  void didUpdateWidget(SearchFeed oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.model != widget.model && widget.withQuery) {
      oldWidget.model.focus.removeListener(_onFocus);
      m.focus.addListener(_onFocus);
    }
    if (revision != m.searchRevision) {
      revision = m.searchRevision;
      reset = true;
    }
    _schedule();
  }

  // Scroll events alone miss the first short page and window resizing.
  // Coalesce all events for a frame, then read the final viewport metrics.
  void _schedule() {
    if (queued) return;
    queued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      queued = false;
      if (!mounted ||
          !scroll.hasClients ||
          !scroll.position.hasContentDimensions) {
        return;
      }
      if (reset) {
        reset = false;
        if (scroll.offset != 0) scroll.jumpTo(0);
      }
      final p = scroll.position;
      final show = p.pixels > math.max(400, p.viewportDimension);
      if (show != showTop) setState(() => showTop = show);
      if (p.viewportDimension > 0 &&
          p.extentAfter <= math.max(200, p.viewportDimension * .55)) {
        m.loadMore();
      }
    });
  }

  void _toTop() {
    if (MediaQuery.disableAnimationsOf(context) ||
        scroll.offset > 4 * scroll.position.viewportDimension) {
      scroll.jumpTo(0);
    } else {
      scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  void dispose() {
    if (widget.withQuery) m.focus.removeListener(_onFocus);
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final view = NotificationListener<ScrollMetricsNotification>(
      onNotification: (event) {
        if (event.depth == 0) _schedule();
        return false;
      },
      child: CustomScrollView(
        key: const PageStorageKey('search'),
        controller: scroll,
        physics: widget.withQuery
            ? null
            : const AlwaysScrollableScrollPhysics(),
        keyboardDismissBehavior: widget.withQuery
            ? ScrollViewKeyboardDismissBehavior.manual
            : ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          ...widget.slivers,
          if (m.searched && m.hits.isNotEmpty && !m.byId && m.error.isEmpty)
            SliverToBoxAdapter(child: _Continuation(m)),
        ],
      ),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        if (widget.withQuery)
          view
        else
          RefreshIndicator(onRefresh: m.reload, child: view),
        if (showTop)
          Positioned(
            right: widget.withQuery ? 20 : 8,
            bottom: 8,
            child: widget.withQuery
                ? f.Tooltip(
                    message: '回到顶部',
                    excludeFromSemantics: true,
                    child: f.Button(
                      onPressed: _toTop,
                      child: const Icon(
                        f.WindowsIcons.up,
                        size: 16,
                        semanticLabel: '回到顶部',
                      ),
                    ),
                  )
                : FloatingActionButton.small(
                    tooltip: '回到顶部',
                    heroTag: null,
                    onPressed: _toTop,
                    child: const Icon(Icons.arrow_upward),
                  ),
          ),
      ],
    );
  }
}

class _Continuation extends StatelessWidget {
  const _Continuation(this.m);
  final AppModel m;

  @override
  Widget build(BuildContext c) {
    if (m.busy) return const SizedBox(height: 64);
    final style = TextStyle(color: palette(c).onSurfaceVariant);
    final Widget status;
    if (m.moreError.isNotEmpty) {
      status = Notice(
        m.moreError,
        error: true,
        retry: () => m.loadMore(retry: true),
      );
    } else if (m.loadingMore) {
      status = Wrap(
        spacing: 10,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          spinner(c, 16),
          Text('正在加载更多…', style: style),
        ],
      );
    } else if (m.hasNext) {
      status = action(c, '加载更多', m.loadMore);
    } else {
      status = Text(
        '已显示全部 ${m.hits.length} 项',
        style: style,
        textAlign: TextAlign.center,
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 12),
      child: Semantics(
        liveRegion: true,
        container: true,
        child: m.moreError.isNotEmpty
            ? Padding(padding: const EdgeInsets.only(bottom: 56), child: status)
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 36),
                  child: Center(child: status),
                ),
              ),
      ),
    );
  }
}

/// SliverMasonryGrid places each card in the shortest column. Cover.result
/// measures the decoded frame, and titles can use either one or two lines.
class SearchWaterfall extends StatelessWidget {
  const SearchWaterfall(this.m, {super.key, required this.tile});
  final AppModel m;
  final Widget Function(BuildContext, SearchHit, double correction) tile;

  @override
  Widget build(BuildContext context) => SliverLayoutBuilder(
    builder: (c, constraints) {
      final desktop = windows(c);
      final gap = desktop ? 16.0 : 12.0;
      // Calculate the height with the full lane width, including the
      // optional gutter. Otherwise a barely overflowing grid can shrink
      // and expand forever as the scrollbar appears and disappears.
      final gutter = desktop ? WindowsScrollBehavior.insetOf(c) : 0.0;
      final width = constraints.crossAxisExtent + gutter;
      final scale = MediaQuery.textScalerOf(c);
      final minWidth = desktop ? 76 + scale.scale(100) : 75 + scale.scale(60);
      final columns = math.max(1, ((width + gap) / (minWidth + gap)).floor());
      return SliverMasonryGrid.count(
        crossAxisCount: columns,
        crossAxisSpacing: gap,
        mainAxisSpacing: gap,
        childCount: m.hits.length,
        itemBuilder: (c, i) => tile(c, m.hits[i], gutter / columns),
      );
    },
  );
}
