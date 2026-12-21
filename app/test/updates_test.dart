import 'dart:async';

import 'package:collection_down/core/bridge/api.dart' as api;
import 'package:collection_down/core/bridge/frb_generated.dart';
import 'package:collection_down/core/model.dart';
import 'package:collection_down/features/update_controller.dart';
import 'package:collection_down/features/updates.dart';
import 'package:collection_down/main.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'ui_test.dart' show prefs;
import 'windows_interaction_test.dart' show DesktopFixture;

const _project = 'https://github.com/heartalborada233/Collection-Down-rs';
const _release = api.ReleaseView(
  version: '0.2.0-rc.1',
  notes: '修复了一个问题。\n改进下载体验。',
  url: '$_project/releases/tag/v0.2.0-rc.1',
  downloads: [
    api.DownloadLink(
      name: 'Collection-Down-0.2.0-rc.1-ios-arm64-unsigned.zip',
      url:
          '$_project/releases/download/v0.2.0-rc.1/Collection-Down-0.2.0-rc.1-ios-arm64-unsigned.zip',
    ),
  ],
);

class _Fixture extends DesktopFixture {
  bool automatic = true, previews = true;
  String? skipped;
  bool fail = false;
  Completer<void>? gate;
  final triggers = <bool>[];

  api.UpdateView result({bool notify = false}) => api.UpdateView(
    current: '0.1.0',
    automatic: automatic,
    prereleases: previews,
    lastChecked: '2026-12-21 08:00',
    status: previews ? '发现新版本' : '已是最新版本',
    notify: notify,
    release: previews ? _release : null,
  );

  @override
  Future<api.UpdateView> crateApiGetUpdateState() async => result();

  @override
  Future<api.UpdateView> crateApiCheckUpdates({required bool manual}) async {
    triggers.add(manual);
    await gate?.future;
    if (fail) throw Exception('网络不可用');
    return result(notify: !manual && skipped == null);
  }

  @override
  Future<api.UpdateView> crateApiSetUpdatePreferences({
    bool? automatic,
    bool? prereleases,
  }) async {
    if (fail) throw Exception('保存失败');
    this.automatic = automatic ?? this.automatic;
    previews = prereleases ?? previews;
    return result();
  }

  @override
  Future<api.UpdateView> crateApiSkipUpdate({required String version}) async {
    skipped = version;
    return result();
  }
}

void main() {
  final fixture = _Fixture();
  setUpAll(() => RustLib.initMock(api: fixture));
  setUp(() {
    fixture.automatic = true;
    fixture.previews = true;
    fixture.skipped = null;
    fixture.fail = false;
    fixture.gate = null;
    fixture.triggers.clear();
  });

  test('Disabled startup, duplicate checks, failure and recovery', () async {
    final controller = UpdateController();
    addTearDown(controller.dispose);
    fixture.automatic = false;
    await controller.start();
    expect(fixture.triggers, isEmpty);
    fixture.gate = Completer<void>();
    final pending = controller.check();
    await controller.check();
    expect(fixture.triggers, [true]);
    fixture.gate!.complete();
    await pending;
    fixture.fail = true;
    await controller.preferences(automatic: true);
    expect(controller.view!.automatic, isFalse);
    expect(controller.error, contains('保存失败'));
    await controller.check();
    expect(controller.error, contains('网络不可用'));
    fixture.fail = false;
    await controller.check();
    expect(controller.error, isEmpty);
    await controller.preferences(prereleases: false);
    expect(controller.view!.release, isNull);
  });

  for (final target in [
    TargetPlatform.windows,
    TargetPlatform.macOS,
    TargetPlatform.linux,
    TargetPlatform.android,
    TargetPlatform.iOS,
  ]) {
    testWidgets(
      '$target · notification, details, settings, manual check and fallback',
      (t) async {
        final mobile =
            target == TargetPlatform.iOS || target == TargetPlatform.android;
        t.view.physicalSize = mobile
            ? const Size(320, 568)
            : const Size(1140, 800);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        await t.pumpWidget(
          ProviderScope(
            overrides: [
              initialProvider.overrideWithValue(prefs()),
              tasksProvider.overrideWith((_) => Stream.value([])),
            ],
            child: CollectionApp(
              desktop: target == TargetPlatform.windows,
              uiTarget: target,
            ),
          ),
        );
        await t.pumpAndSettle();
        final container = ProviderScope.containerOf(
          t.element(find.byType(CollectionApp)),
          listen: false,
        );
        Future<void> tap(String label) async {
          final button = find.text(label);
          await t.ensureVisible(button);
          await t.pumpAndSettle();
          await t.tap(button);
          await t.pumpAndSettle();
        }

        final urls = <String>[];
        t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/url_launcher'),
          (call) async {
            urls.add(call.arguments['url'] as String);
            return urls.last != _project;
          },
        );
        final updates = container.read(updatesProvider);
        await updates.start();
        await updates.start();
        await t.pumpAndSettle();
        expect(fixture.triggers, [false]);
        expect(find.text('稍后提醒'), findsOneWidget);
        await t.tap(find.text('查看更新'));
        await t.pumpAndSettle();
        expect(find.text('更新日志'), findsOneWidget);
        expect(find.textContaining('未签名'), findsOneWidget);
        expect(find.text('下载安装包'), findsOneWidget);
        expect(urls, isEmpty);
        await tap('下载安装包');
        await tap('在 GitHub 查看此版本');
        expect(urls, [_release.downloads.single.url, _release.url]);
        urls.clear();
        await t.tap(find.text('关闭'));
        await t.pumpAndSettle();
        final model = container.read(appProvider);
        model.navigate(2);
        await t.pumpAndSettle();
        final list = find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        );
        if (find.byType(UpdateSettings).evaluate().isEmpty) {
          await t.scrollUntilVisible(
            find.byType(UpdateSettings),
            240,
            scrollable: list.last,
            maxScrolls: 15,
          );
        }
        expect(find.text('新版本 v0.2.0-rc.1'), findsOneWidget);
        expect(find.text('启动时自动检查更新'), findsOneWidget);
        expect(find.text('接收预发布版'), findsOneWidget);
        await tap('检查更新');
        expect(fixture.triggers, [false, true]);
        await tap('问题反馈');
        await tap('版本发布');
        await tap('GitHub 主页');
        expect(urls, ['$_project/issues', '$_project/releases', _project]);
        expect(find.text('复制链接'), findsOneWidget);
        expect(find.text(_project), findsOneWidget);
        String? copied;
        t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              copied = call.arguments['text'] as String;
            }
            return null;
          },
        );
        await tap('复制链接');
        expect(copied, _project);
        await tap('启动时自动检查更新');
        expect(fixture.automatic, isFalse);
        await tap('接收预发布版');
        await t.pumpAndSettle();
        expect(find.text('已是最新版本'), findsOneWidget);
        expect(find.text('查看更新'), findsNothing);
        expect(t.takeException(), isNull);
      },
    );
  }

  test(
    'Skip suppresses automatic reminder but leaves the badge and manual access',
    () async {
      final controller = UpdateController();
      addTearDown(controller.dispose);
      await controller.start();
      expect(controller.notice, isTrue);
      await controller.skip(_release.version);
      expect(fixture.skipped, _release.version);
      expect(controller.notice, isFalse);
      expect(controller.view!.release, isNotNull);
      await controller.check();
      expect(controller.view!.release!.version, _release.version);
    },
  );
}
