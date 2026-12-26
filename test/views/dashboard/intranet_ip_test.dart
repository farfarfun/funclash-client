import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funclash/providers/app.dart';
import 'package:funclash/providers/config.dart';
import 'package:funclash/views/dashboard/widgets/intranet_ip.dart';
import 'package:funclash/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/test_app.dart';

void main() {
  testWidgets(
    'hiding the local IP removes its tooltip and semantics immediately',
    (tester) async {
      const address = '2001:db8:1234:5678:1234:5678:abcd:1234';
      final semantics = tester.ensureSemantics();
      addTearDown(semantics.dispose);
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container.read(localIpProvider.notifier).value = address;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const TestApp(
            child: Scaffold(body: SizedBox(width: 138, child: IntranetIP())),
          ),
        ),
      );
      expect(find.text(address), findsOneWidget);
      expect(find.byTooltip(address), findsOneWidget);
      expect(tester.widget<CommonCard>(find.byType(CommonCard)).inert, isTrue);

      final settings = container.read(appSettingProvider.notifier);
      settings.update((state) => state.copyWith(hideIp: true));
      await tester.pump();
      expect(find.text('••••'), findsOneWidget);
      expect(find.text(address), findsNothing);
      expect(find.byTooltip(address), findsNothing);
      expect(find.bySemanticsLabel(RegExp('2001:db8')), findsNothing);

      container.read(localIpProvider.notifier).value = '192.0.2.11';
      await tester.pump();
      expect(find.text('192.0.2.11'), findsNothing);
      settings.update((state) => state.copyWith(hideIp: false));
      await tester.pump();
      expect(find.text('192.0.2.11'), findsOneWidget);
    },
  );
}
