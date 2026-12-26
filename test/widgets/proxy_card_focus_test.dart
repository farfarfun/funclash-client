import 'dart:async';

import 'package:funclash/common/common.dart' show delayTestKey;
import 'package:funclash/enum/enum.dart';
import 'package:funclash/icons/icons.dart';
import 'package:funclash/models/models.dart';
import 'package:funclash/providers/providers.dart';
import 'package:funclash/state.dart';
import 'package:funclash/views/proxies/card.dart';
import 'package:funclash/widgets/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

const _testUrl = 'https://example.com/generate_204';

class _RecordingProxiesAction extends ProxiesAction {
  static final List<String> tested = [];
  static final List<String> selected = [];
  static Completer<void>? hold;

  @override
  void changeProxyDebounce(String groupName, String proxyName) {
    selected.add(proxyName);
  }

  @override
  Future<void> proxyDelayTest(Proxy proxy, [String? testUrl]) async {
    tested.add(proxy.name);
    await hold?.future;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ProviderContainer container;
  late String choice;

  setUp(() {
    choice = 'proxy 0';
    _RecordingProxiesAction.tested.clear();
    _RecordingProxiesAction.selected.clear();
    _RecordingProxiesAction.hold = null;
    container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(TestProfiles.new),
        selectedProxyNameProvider('group').overrideWith((ref) => choice),
        proxiesActionProvider.overrideWith(_RecordingProxiesAction.new),
        delayDataSourceProvider.overrideWithBuild(
          (_, _) => {
            _testUrl: {'proxy 0': 123, 'proxy 1': 456},
          },
        ),
      ],
    );
    globalState.container = container;
    container.read(viewSizeProvider.notifier).value = const Size(900, 600);
  });

  tearDown(() => container.dispose());

  Future<void> pumpCards(WidgetTester tester, ProxyCardType type, {int count = 2}) async {
    tester.view.physicalSize = const Size(900, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          homeBuilder: (child) => Scaffold(body: child),
          child: Column(
            children: [
              for (var index = 0; index < count; index++)
                SizedBox(
                  height: 120,
                  child: ProxyCard(
                    key: ValueKey('proxy $index'),
                    groupName: 'group',
                    testUrl: _testUrl,
                    proxy: Proxy(name: 'proxy $index', type: 'Shadowsocks'),
                    groupType: GroupType.Selector,
                    type: type,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('only the previous and next selected cards rebuild', (tester) async {
    await pumpCards(tester, ProxyCardType.min, count: 4);
    List<CommonCard> cards() => tester.widgetList<CommonCard>(
      find.descendant(of: find.byType(ProxyCard), matching: find.byType(CommonCard)),
    ).toList();
    var previous = cards();
    expect(previous, hasLength(4));
    for (final selected in [1, 2, 0]) {
      choice = 'proxy $selected';
      container.invalidate(selectedProxyNameProvider('group'));
      await tester.pump();
      final current = cards();
      expect(current.where((card) => card.isSelected).single, current[selected]);
      expect(current.where((card) => !previous.contains(card)), hasLength(2));
      previous = current;
    }
  });

  Future<void> focusCard(WidgetTester tester, int index) async {
    for (var attempt = 0; attempt < 10; attempt++) {
      final context = FocusManager.instance.primaryFocus?.context;
      if (context?.findAncestorWidgetOfExactType<ProxyCard>()?.key ==
          ValueKey('proxy $index')) {
        return;
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    fail('proxy card $index was not reachable by tab');
  }

  for (final type in ProxyCardType.values) {
    testWidgets('arrow right from a ${type.name} proxy card focuses its '
        'delay control', (tester) async {
      await pumpCards(tester, type);

      for (var index = 0; index < 2; index++) {
        await focusCard(tester, index);

        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();

        final focusNode = FocusManager.instance.primaryFocus;
        expect(focusNode, isA<SkipTraversalFocusNode>());
        expect(
          find.descendant(
            of: find.byWidget(focusNode!.context!.widget),
            matching: find.text(index == 0 ? '123 ms' : '456 ms'),
          ),
          findsOneWidget,
        );
      }
    });
  }

  testWidgets('busy delay controls consume taps without selecting the node', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    addTearDown(semantics.dispose);
    await pumpCards(tester, ProxyCardType.min, count: 3);
    final idle = find.bySemanticsLabel('Delay test · proxy 2');
    final target = tester.getRect(idle);
    expect(target.width, greaterThanOrEqualTo(48));
    expect(target.height, greaterThanOrEqualTo(36));

    final key = delayTestKey(_testUrl, 'proxy 2');
    final pending = container.read(pendingDelayTestsProvider.notifier);
    pending.apply(acquired: [key]);
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Delay test · proxy 2 · Queued'));
    pending.apply(started: [key]);
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Delay test · proxy 2 · Testing'));
    expect(_RecordingProxiesAction.tested, isEmpty);
    expect(_RecordingProxiesAction.selected, isEmpty);

    pending.apply(finished: [key]);
    await tester.pumpAndSettle();
    await tester.tapAt(target.topLeft + const Offset(3, 3));
    await tester.pump();
    expect(_RecordingProxiesAction.tested, ['proxy 2']);
    expect(_RecordingProxiesAction.selected, isEmpty);
  });

  testWidgets('a failed dispatch unlocks the delay control for retry', (
    tester,
  ) async {
    await pumpCards(tester, ProxyCardType.shrink);
    final release = Completer<void>();
    _RecordingProxiesAction.hold = release;
    await tester.tap(find.text('123 ms'));
    await tester.tap(find.text('123 ms'));
    expect(_RecordingProxiesAction.tested, ['proxy 0']);
    _RecordingProxiesAction.hold = null;
    release.completeError(StateError('test failed'));
    await tester.pump();
    await tester.tap(find.text('123 ms'));
    await tester.pump();
    expect(_RecordingProxiesAction.tested, ['proxy 0', 'proxy 0']);
    expect(_RecordingProxiesAction.selected, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the selected node reserves a separate slot for its check', (
    tester,
  ) async {
    await pumpCards(tester, ProxyCardType.min);
    final check = find.byWidgetPredicate(
      (widget) => widget is GlyphIcon && widget.glyph == AppGlyphs.checkCircle,
    );
    expect(check, findsOneWidget);
    expect(
      tester.getRect(find.byType(EmojiText).first).right,
      lessThan(tester.getRect(check).left),
    );
    await tester.tap(find.text('123 ms'));
    await tester.pump();
    expect(_RecordingProxiesAction.tested, ['proxy 0']);
  });

  testWidgets('tab walks card to card without stopping on the delay control', (
    tester,
  ) async {
    await pumpCards(tester, ProxyCardType.shrink);

    await focusCard(tester, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();

    final context = FocusManager.instance.primaryFocus?.context;
    expect(
      context?.findAncestorWidgetOfExactType<ProxyCard>()?.key,
      const ValueKey('proxy 1'),
    );
  });

  testWidgets('enter on the delay control runs the delay test', (tester) async {
    await pumpCards(tester, ProxyCardType.shrink);

    await focusCard(tester, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus, isA<SkipTraversalFocusNode>());

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();

    expect(_RecordingProxiesAction.tested, ['proxy 0']);
  });
}
