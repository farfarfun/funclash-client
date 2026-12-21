import 'package:flutter_test/flutter_test.dart';
import 'package:funclash_controller/widgets/connection_summary.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('session actions remain reachable at enlarged text sizes', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    for (final width in [320.0, 800.0, 1280.0]) {
      tester.view.physicalSize = Size(width, 1024);
      final taps = <String>[];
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
                group: 'Automatic',
                node: '東京' * 100,
                onNode: () => taps.add('node'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      for (final label in ['Добавить профиль', '配置', 'Automatic']) {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }
      expect(taps, ['run', 'profile', 'node']);
    }
  });
}
