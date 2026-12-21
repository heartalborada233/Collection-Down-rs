import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'theme.dart';

/// Keeps preview controls outside the media, including for transparent images.
class BreezePreview extends StatelessWidget {
  const BreezePreview({
    super.key,
    required this.name,
    required this.transform,
    required this.zoomable,
    required this.playing,
    required this.child,
    this.previous,
    this.next,
    this.counter,
    this.toggle,
    this.player,
    this.fullscreen,
  });

  final String name;
  final String? counter;
  final TransformationController transform;
  final bool zoomable, playing;
  final VoidCallback? previous, next, toggle, fullscreen;
  final Widget child;
  final Player? player;

  void zoom(double factor) {
    final scale = transform.value.getMaxScaleOnAxis();
    final ratio = (scale * factor).clamp(.5, 10.0) / scale;
    transform.value = transform.value.clone()
      ..scaleByDouble(ratio, ratio, 1, 1);
  }

  void seek(Player movie, int seconds) {
    final target = movie.state.position.inMilliseconds + seconds * 1000;
    movie.seek(
      Duration(
        milliseconds: target.clamp(0, movie.state.duration.inMilliseconds),
      ),
    );
  }

  void reset() => transform.value = Matrix4.identity();

  @override
  Widget build(BuildContext context) {
    final pal = BreezePalette.of(context);
    final movie = player;
    return CallbackShortcuts(
      bindings: {
        if (movie == null) ...{
          const SingleActivator(LogicalKeyboardKey.arrowLeft): ?previous,
          const SingleActivator(LogicalKeyboardKey.arrowRight): ?next,
        } else ...{
          const SingleActivator(LogicalKeyboardKey.space): movie.playOrPause,
          const SingleActivator(LogicalKeyboardKey.keyF): ?fullscreen,
          const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
              seek(movie, -5),
          const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
              seek(movie, 5),
        },
        if (zoomable) ...{
          const SingleActivator(LogicalKeyboardKey.equal, control: true): () =>
              zoom(1.25),
          const SingleActivator(LogicalKeyboardKey.minus, control: true): () =>
              zoom(.8),
          const SingleActivator(LogicalKeyboardKey.digit0, control: true):
              reset,
        },
      },
      child: Focus(
        autofocus: true,
        child: Column(
          children: [
            Container(
              height: 38,
              color: pal.header,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                children: [
                  Icon(
                    movie == null ? Icons.image_outlined : Icons.movie_outlined,
                    size: 18,
                    color: pal.accentButton,
                  ),
                  Expanded(
                    child: Text(
                      name,
                      maxLines: 1,
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  BreezeToolButton(
                    icon: Icons.close,
                    tooltip: '关闭预览',
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ColoredBox(
                color: const Color(0xff101114),
                child: SizedBox.expand(child: child),
              ),
            ),
            SizedBox(
              height: 48,
              child: LayoutBuilder(
                builder: (c, box) {
                  final compact = box.maxWidth < 560;
                  return Row(
                    children: [
                      const SizedBox(width: 6),
                      if (counter != null && (!compact || movie == null)) ...[
                        BreezeToolButton(
                          icon: Icons.chevron_left,
                          tooltip: '上一个文件',
                          onPressed: previous,
                        ),
                        if (box.maxWidth > 390) Text(counter!),
                        BreezeToolButton(
                          icon: Icons.chevron_right,
                          tooltip: '下一个文件',
                          onPressed: next,
                        ),
                      ],
                      if (movie != null) ...[
                        Expanded(child: _Transport(movie)),
                        if (fullscreen != null)
                          BreezeToolButton(
                            icon: Icons.fullscreen,
                            tooltip: '全屏',
                            onPressed: fullscreen,
                          ),
                      ] else ...[
                        if (toggle != null)
                          BreezeToolButton(
                            icon: playing ? Icons.pause : Icons.play_arrow,
                            tooltip: playing ? '暂停' : '播放',
                            onPressed: toggle,
                          ),
                        const Spacer(),
                        if (zoomable) ...[
                          BreezeToolButton(
                            icon: Icons.remove,
                            tooltip: '缩小',
                            onPressed: () => zoom(.8),
                          ),
                          ValueListenableBuilder(
                            valueListenable: transform,
                            builder: (_, matrix, _) => TextButton(
                              onPressed: reset,
                              child: Text(
                                '${(matrix.getMaxScaleOnAxis() * 100).round()}%',
                              ),
                            ),
                          ),
                          BreezeToolButton(
                            icon: Icons.add,
                            tooltip: '放大',
                            onPressed: () => zoom(1.25),
                          ),
                          if (!compact)
                            OutlinedButton.icon(
                              onPressed: reset,
                              icon: const Icon(Icons.fit_screen, size: 18),
                              label: const Text('适应窗口'),
                            ),
                        ],
                      ],
                      const SizedBox(width: 10),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Transport extends StatefulWidget {
  const _Transport(this.player);
  final Player player;

  @override
  State<_Transport> createState() => _TransportState();
}

class _TransportState extends State<_Transport> {
  Player get player => widget.player;
  double unmutedVolume = 100;

  String time(Duration d) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.inMinutes)}:${two(d.inSeconds.remainder(60))}';
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final full = box.maxWidth >= 540;
      return Row(
        children: [
          StreamBuilder(
            stream: player.stream.playing,
            initialData: player.state.playing,
            builder: (c, s) {
              final playing = s.data == true;
              return BreezeToolButton(
                icon: playing ? Icons.pause : Icons.play_arrow,
                tooltip: playing ? '暂停' : '播放',
                onPressed: player.playOrPause,
              );
            },
          ),
          Expanded(
            child: StreamBuilder(
              stream: player.stream.duration,
              initialData: player.state.duration,
              builder: (c, duration) {
                final total = duration.data ?? Duration.zero;
                return StreamBuilder(
                  stream: player.stream.position,
                  initialData: player.state.position,
                  builder: (c, pos) {
                    final now = pos.data ?? Duration.zero;
                    final max = total.inMilliseconds.toDouble();
                    return Row(
                      children: [
                        if (full) Text(time(now)),
                        Expanded(
                          child: Slider(
                            value: now.inMilliseconds.clamp(0, max).toDouble(),
                            max: max,
                            onChanged: max > 0
                                ? (v) => player.seek(
                                    Duration(milliseconds: v.round()),
                                  )
                                : null,
                          ),
                        ),
                        if (full) Text(time(total)),
                      ],
                    );
                  },
                );
              },
            ),
          ),
          StreamBuilder(
            stream: player.stream.volume,
            initialData: player.state.volume,
            builder: (c, v) {
              final volume = (v.data ?? 0).clamp(0.0, 100.0);
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  BreezeToolButton(
                    icon: volume > 0
                        ? Icons.volume_up_outlined
                        : Icons.volume_off_outlined,
                    tooltip: volume > 0 ? '静音' : '取消静音',
                    onPressed: () {
                      if (volume > 0) unmutedVolume = volume;
                      player.setVolume(volume > 0 ? 0 : unmutedVolume);
                    },
                  ),
                  if (full)
                    SizedBox(
                      width: 108,
                      child: Slider(
                        value: volume,
                        max: 100,
                        onChanged: player.setVolume,
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      );
    },
  );
}
