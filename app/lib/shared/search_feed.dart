import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart' as cu;
import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:material_ui/material_ui.dart';

import '../core/model.dart';
import '../platforms/apple/glass.dart';
import '../platforms/apple/icons.dart';
import '../platforms/controls.dart';
import '../platforms/linux/theme.dart';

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
    this.alongsideDetail = false,
    this.bottomPadding = 0,
  });
  final AppModel model;
  final List<Widget> slivers;
  final bool withQuery;
  final bool alongsideDetail;
  final double bottomPadding;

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
      _rememberOffset(scroll.offset);
      _schedule();
    });
    _schedule();
  }

  void _rememberOffset(double pixels) {
    if (m.searchRevision == revision && !reset) {
      m.searchOffset = math.max(0, pixels);
    }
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
        m.loadMore(alongsideDetail: widget.alongsideDetail);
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
    final isMac = appleDesktop(c);
    final isIos = applePhone(c);
    final isBreeze = breeze(c);
    final isApple = isMac || isIos;
    final view = NotificationListener<ScrollMetricsNotification>(
      onNotification: (event) {
        if (event.depth == 0) {
          // Masonry can correct the anchor during layout without notifying
          // the scroll controller (e.g. a resize while deep in the feed).
          _rememberOffset(event.metrics.pixels);
          _schedule();
        }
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
          if (isIos && !widget.withQuery && m.searched && !m.byId)
            cu.CupertinoSliverRefreshControl(onRefresh: m.reload),
          ...widget.slivers,
          if (m.searched && m.hits.isNotEmpty && !m.byId && m.error.isEmpty)
            SliverToBoxAdapter(child: _Continuation(m, widget.alongsideDetail)),
          if (widget.bottomPadding > 0)
            SliverToBoxAdapter(child: SizedBox(height: widget.bottomPadding)),
        ],
      ),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        if (widget.withQuery || isApple || isBreeze)
          view
        else
          RefreshIndicator(onRefresh: m.reload, child: view),
        if (showTop)
          Positioned(
            right: widget.withQuery ? 20 : 8,
            bottom: widget.bottomPadding > 0 ? widget.bottomPadding + 8 : 8,
            child: widget.withQuery
                ? f.Tooltip(
                    message: '回到顶部',
                    excludeFromSemantics: true,
                    child: SizedBox.square(
                      dimension: 36,
                      child: f.Button(
                        onPressed: _toTop,
                        style: const f.ButtonStyle(
                          padding: WidgetStatePropertyAll(EdgeInsets.zero),
                        ),
                        child: const Center(
                          child: Icon(
                            f.WindowsIcons.up,
                            size: 14,
                            semanticLabel: '回到顶部',
                          ),
                        ),
                      ),
                    ),
                  )
                : isApple
                ? LiquidGlassIconButton(
                    icon: AppleIcons.chevronUp,
                    tooltip: '回到顶部',
                    size: isMac ? 34 : 44,
                    iconSize: isMac ? 16 : 19,
                    standalone: true,
                    desktop: isMac,
                    onPressed: _toTop,
                  )
                : isBreeze
                ? BreezeToolButton(
                    icon: Icons.keyboard_arrow_up,
                    tooltip: '回到顶部',
                    size: 32,
                    iconSize: 20,
                    bordered: true,
                    backgroundColor: BreezePalette.of(c).window,
                    onPressed: _toTop,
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
  const _Continuation(this.m, this.alongsideDetail);
  final bool alongsideDetail;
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
        retry: () => m.loadMore(retry: true, alongsideDetail: alongsideDetail),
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
      status = action(
        c,
        '加载更多',
        () => m.loadMore(alongsideDetail: alongsideDetail),
      );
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

/// SliverLayoutBuilder also runs for scroll offset and paint extent changes.
/// Reuse the delegate until the column count or its input data changes.
class SearchWaterfall extends StatelessWidget {
  const SearchWaterfall(
    this.m, {
    super.key,
    required this.tile,
    this.tileExtent,
  });
  final AppModel m;
  final Widget Function(BuildContext, SearchHit, double correction) tile;
  final double Function(SearchHit, double width)? tileExtent;

  @override
  Widget build(BuildContext context) {
    final desktop = windows(context);
    final gap = desktop ? 16.0 : 12.0;
    final gutter = desktop ? WindowsScrollBehavior.insetOf(context) : 0.0;
    final scale = MediaQuery.textScalerOf(context);
    final minWidth = desktop ? 76 + scale.scale(100) : 75 + scale.scale(60);
    final hits = m.hits;
    final extent = tileExtent;
    int? lastColumns;
    SliverMasonryGrid? grid;
    return SliverLayoutBuilder(
      builder: (c, constraints) {
        // Include the gutter for both column count and tile height, so a
        // barely overflowing grid won't oscillate as the thumb appears.
        final width = constraints.crossAxisExtent + gutter;
        final columns = math.max(1, ((width + gap) / (minWidth + gap)).floor());
        if (columns == lastColumns) return grid!;
        lastColumns = columns;
        final correction = gutter / columns;
        return grid = SliverMasonryGrid.count(
          key: ValueKey(m.searchRevision),
          crossAxisCount: columns,
          crossAxisSpacing: gap,
          mainAxisSpacing: gap,
          childCount: hits.length,
          mainAxisExtentBuilder: extent == null
              ? null
              : (i, width) => i < hits.length
                    ? extent(hits[i], width + correction)
                    : null,
          itemBuilder: (c, i) => tile(c, hits[i], correction),
        );
      },
    );
  }
}
