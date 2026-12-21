import 'package:media_kit/media_kit.dart' show Media;

import '../core/bridge/api.dart' show PreviewView;

/// Each viewer consumes one ordered set of URLs, plus at most one refresh.
/// A local preview has no refresh callback and never falls back to the network.
class VideoSources {
  VideoSources(this._view, {this.refresh});

  PreviewView _view;
  final Future<PreviewView> Function()? refresh;
  int _index = 0;
  bool _refreshed = false;

  Future<Media> next() async {
    final reload = refresh;
    if (_index > _view.mirrors.length && !_refreshed && reload != null) {
      _refreshed = true;
      _view = await reload();
      _index = 0;
    }
    if (_index > _view.mirrors.length) {
      throw Exception(
        reload == null ? '无法播放本地视频，请检查文件或使用外部播放器' : '视频播放失败，请检查网络或重新获取详情',
      );
    }
    final url = _index == 0 ? _view.location : _view.mirrors[_index - 1];
    _index++;
    final http = url.startsWith('https://') || url.startsWith('http://');
    return Media(
      url,
      httpHeaders: http
          ? {'Referer': 'https://www.bilibili.com/', 'User-Agent': _view.agent}
          : null,
    );
  }
}
