import 'dart:io';

import 'package:collection_down/core/bridge/api.dart' show PreviewView;
import 'package:collection_down/features/video_sources.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('retry mirrors in order, then refresh once with new HTTP headers', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    addTearDown(() async {
      client.close(force: true);
      await server.close(force: true);
    });
    final requests = <String>[];
    server.listen((request) {
      final headers = request.headers;
      requests.add(
        '${request.uri.path} ${headers.value("user-agent")} ${headers.value("referer")}',
      );
      request.response.statusCode = request.uri.path == '/d' ? 200 : 403;
      request.response.close();
    });
    final base = 'http://127.0.0.1:${server.port}';
    var refreshes = 0;
    final sources = VideoSources(
      PreviewView(location: '$base/a', mirrors: ['$base/b'], agent: 'old'),
      refresh: () async {
        refreshes++;
        return PreviewView(
          location: '$base/c',
          mirrors: ['$base/d'],
          agent: 'new',
        );
      },
    );
    for (final status in [403, 403, 403, 200]) {
      final media = await sources.next();
      final request = await client.getUrl(Uri.parse(media.uri));
      media.httpHeaders!.forEach(request.headers.set);
      final response = await request.close();
      await response.drain<void>();
      expect(response.statusCode, status);
    }
    expect(requests, [
      '/a old https://www.bilibili.com/',
      '/b old https://www.bilibili.com/',
      '/c new https://www.bilibili.com/',
      '/d new https://www.bilibili.com/',
    ]);
    await expectLater(
      sources.next(),
      throwsA(predicate((e) => '$e'.contains('网络'))),
    );
    expect(refreshes, 1);
  });
  test('local failures stay local and do not send HTTP headers', () async {
    final sources = VideoSources(
      const PreviewView(location: 'broken.mp4', mirrors: [], agent: ''),
    );
    expect((await sources.next()).httpHeaders, isNull);
    await expectLater(
      sources.next(),
      throwsA(predicate((e) => '$e'.contains('本地'))),
    );
  });
}
