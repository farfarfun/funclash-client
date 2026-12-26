import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:funclash_controller/common/api_worker_native.dart';
import 'package:funclash_controller/common/subscription_quota.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funclash_controller/widgets/connection_summary.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('both dashboards use the API notice for the current quota', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final expires = DateTime.utc(2026);
    invokeApi = (request) async {
      final input = jsonDecode(request) as Map;
      expect(input['op'], 'update');
      expect(input['action'], 'notice');
      expect(input['expires'], expires.millisecondsSinceEpoch);
      expect(input['usage'], 0.91);
      return '{"notice":"soon","next":null}';
    };
    final notice = subscriptionNotice((expires: expires, usage: 0.91));
    expect(await container.read(notice.future), 'soon');
  });

  testWidgets('session actions remain reachable at enlarged text sizes', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    for (final width in [320.0, 800.0, 1280.0]) {
      tester.view.physicalSize = Size(width, 1024);
      final taps = <String>[];
      final group = 'Automatic' * 20;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(
                textScaler: TextScaler.linear(width == 320 ? 2.0 : 1.0),
                disableAnimations: true,
              ),
              child: ConnectionSummary(
                device: 'host.example.invalid',
                status: 'Остановлено',
                running: false,
                action: 'Добавить профиль',
                onAction: () => taps.add('run'),
                profileLabel: '配置',
                profile: 'Profile' * 50,
                onProfile: () => taps.add('profile'),
                group: group,
                delay: '1234 ms',
                node: '東京' * 100,
                onNode: () => taps.add('node'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        find.byWidgetPredicate((w) => w is Tooltip && w.message == group),
        findsOneWidget,
      );
      final latency = tester.getRect(find.text('1234 ms'));
      expect(
        latency.left,
        greaterThan(tester.getTopRight(find.text(group)).dx),
      );
      expect(latency.right, lessThan(width));
      for (final label in ['Добавить профиль', '配置', '1234 ms']) {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }
      expect(taps, ['run', 'profile', 'node']);
    }
  });
}
