import 'package:collection_down/platforms/windows/preview.dart';
import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';

class _Playback extends PlatformPlayer {
  _Playback() : super(configuration: const PlayerConfiguration()) {
    state = const PlayerState(duration: Duration(seconds: 30), volume: 65);
  }

  @override
  Future<void> playOrPause() async {
    state = state.copyWith(playing: !state.playing);
    playingController.add(state.playing);
  }

  @override
  Future<void> seek(Duration duration) async {
    state = state.copyWith(position: duration);
    positionController.add(duration);
  }

  @override
  Future<void> setVolume(double volume) async {
    state = state.copyWith(volume: volume);
    volumeController.add(volume);
  }
}

void main() {
  testWidgets(
    'Windows video controls keep focus, seek, mute and release listeners',
    (t) async {
      final backend = _Playback();
      final player = Player(platformPlayer: backend);
      await t.pumpWidget(f.FluentApp(home: VideoControls(player)));
      await t.pumpAndSettle();
      Future<void> key(LogicalKeyboardKey key) async {
        await t.sendKeyEvent(key);
        await t.pump();
      }

      await key(LogicalKeyboardKey.space);
      expect(player.state.playing, isTrue);
      await key(LogicalKeyboardKey.arrowRight);
      expect(player.state.position, const Duration(seconds: 5));
      await key(LogicalKeyboardKey.arrowLeft);
      await key(LogicalKeyboardKey.arrowLeft);
      expect(player.state.position, Duration.zero);
      await key(LogicalKeyboardKey.arrowUp);
      expect(player.state.volume, 70);
      await key(LogicalKeyboardKey.keyM);
      expect(player.state.volume, 0);
      await key(LogicalKeyboardKey.keyM);
      expect(player.state.volume, 70);
      await key(LogicalKeyboardKey.arrowDown);
      expect(player.state.volume, 65);
      final slider = find.byWidgetPredicate(
        (w) => w is MediaSlider && w.name == '播放进度',
      );
      await t.tapAt(t.getCenter(slider));
      await t.pump();
      expect(player.state.position.inMilliseconds, closeTo(15000, 250));
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump(const Duration(seconds: 4));
      await player.dispose();
      expect(t.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );
}
