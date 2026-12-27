import 'package:funclash/common/common.dart';
import 'package:funclash/icons/icons.dart';
import 'package:funclash/manager/hotkey_manager.dart';
import 'package:funclash/models/models.dart';
import 'package:funclash/providers/app.dart';
import 'package:funclash/widgets/widgets.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/glyph_finders.dart';
import '../helpers/test_app.dart';

Future<void> _sendFind(WidgetTester tester) async {
  final modifier = controlSingleActivator(LogicalKeyboardKey.keyF).meta
      ? LogicalKeyboardKey.metaLeft
      : LogicalKeyboardKey.controlLeft;
  await tester.sendKeyDownEvent(modifier);
  await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
  await tester.sendKeyUpEvent(modifier);
  await tester.pumpAndSettle();
}

Widget _page({
  ValueChanged<String>? onSearch,
  List<Widget> actions = const [],
  List<IconButtonData> searchActions = const [],
}) {
  return CommonScaffold(
    title: 'Page',
    searchState: onSearch == null
        ? null
        : AppBarSearchState(onSearch: onSearch),
    actions: actions,
    searchActions: searchActions,
    body: const SizedBox.expand(),
  );
}

void main() {
  testWidgets('long filters stay in one row and clear separately from text', (
    tester,
  ) async {
    final key = GlobalKey<CommonScaffoldState>();
    final events = <List<String>>[];
    String? query;
    await tester.pumpWidget(
      TestApp(
        wrapInProviderScope: true,
        child: CommonScaffold(
          key: key,
          title: 'Filters',
          searchState: AppBarSearchState(onSearch: (text) => query = text),
          onKeywordsUpdate: events.add,
          body: const SizedBox.expand(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _sendFind(tester);
    await tester.enterText(find.byType(TextField), 'example');
    await tester.pumpAndSettle();
    final long = 'alpha' * 50;
    key.currentState!.addKeyword(long);
    key.currentState!.addKeyword(long);
    key.currentState!.addKeyword('DNS');
    await tester.pumpAndSettle();
    expect(events, [
      [long],
      [long, 'DNS'],
    ]);
    expect(
      tester.getCenter(find.text('DNS')).dy,
      tester.getCenter(find.text(long)).dy,
    );
    await tester.tap(find.byTooltip('Clear all filters'));
    await tester.pumpAndSettle();
    expect(events.last, isEmpty);
    expect(query, 'example');
    expect(find.text('example'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('search and escape leave the active IME candidate alone', (tester) async {
    await tester.pumpWidget(TestApp(
      overrides: [safeModeProvider.overrideWithValue(true)],
      child: const Scaffold(body: Text('home')),
    ));
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push(MaterialPageRoute<void>(
      builder: (_) => HotKeyManager(child: _page(onSearch: (_) {})),
    ));
    await tester.pumpAndSettle();
    await _sendFind(tester);
    final controller = tester.widget<TextField>(find.byType(TextField)).controller!;
    controller.value = const TextEditingValue(
      text: 'han',
      composing: TextRange(start: 0, end: 3),
      selection: TextSelection.collapsed(offset: 3),
    );
    await tester.pump();
    await _sendFind(tester);
    expect(controller.selection.isCollapsed, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    controller.clearComposing();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(navigator.canPop(), isTrue);
  });

  testWidgets('details support selection, copy hints and large text in both themes', (tester) async {
    for (final brightness in Brightness.values) {
      await tester.pumpWidget(TestApp(
        wrapInProviderScope: true,
        child: Theme(
          data: ThemeData(brightness: brightness),
          child: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: Scaffold(
              body: SizedBox(
                width: 300,
                child: DetailRow.text(
                  title: 'First byte after connection',
                  value: '1234.567 ms',
                ),
              ),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(SelectionArea), findsOneWidget);
      expect(find.byWidgetPredicate((w) => w is Semantics && w.properties.hint == 'Copy'),
          findsOneWidget);
    }
  });

  testWidgets('the find shortcut opens search and refocuses the field', (
    tester,
  ) async {
    await tester.pumpWidget(
      TestApp(wrapInProviderScope: true, child: _page(onSearch: (_) {})),
    );

    await _sendFind(tester);
    expect(find.byType(TextField), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'needle');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();

    await _sendFind(tester);
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.focusNode!.hasFocus, isTrue);
    expect(
      field.controller!.selection,
      const TextSelection(baseOffset: 0, extentOffset: 6),
    );
  });

  testWidgets('clearing an unfocused search lets typing resume immediately', (
    tester,
  ) async {
    final queries = <String>[];
    await tester.pumpWidget(
      TestApp(wrapInProviderScope: true, child: _page(onSearch: queries.add)),
    );
    await _sendFind(tester);
    final field = tester.widget<TextField>(find.byType(TextField));
    await tester.enterText(find.byType(TextField), 'previous');
    field.focusNode!.unfocus();
    await tester.pumpAndSettle();
    expect(field.focusNode!.hasFocus, isFalse);

    final clear = find.byTooltip('Clear search');
    await tester.tap(clear);
    await tester.pumpAndSettle();
    expect(field.focusNode!.hasFocus, isTrue);
    expect(field.controller!.text, isEmpty);
    tester.testTextInput.enterText('next');
    await tester.pumpAndSettle();
    expect(queries, ['previous', '', 'next']);
    expect(field.controller!.text, 'next');

    await tester.tap(clear);
    await tester.pumpAndSettle();
    await tester.tap(clear);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Page'), findsOneWidget);
  });

  testWidgets('the find shortcut leaves a page without search alone', (
    tester,
  ) async {
    await tester.pumpWidget(TestApp(wrapInProviderScope: true, child: _page()));

    await _sendFind(tester);

    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('the find shortcut skips a page under another route', (
    tester,
  ) async {
    await tester.pumpWidget(
      TestApp(wrapInProviderScope: true, child: _page(onSearch: (_) {})),
    );
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));

    navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('covering route')),
      ),
    );
    await tester.pumpAndSettle();
    await _sendFind(tester);
    expect(find.byType(TextField, skipOffstage: false), findsNothing);

    navigator.pop();
    await tester.pumpAndSettle();
    await _sendFind(tester);
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('the find shortcut skips an inactive page', (tester) async {
    final searches = <String>[];
    await tester.pumpWidget(
      TestApp(
        wrapInProviderScope: true,
        child: PageActivityScope(
          isActive: false,
          child: _page(onSearch: searches.add),
        ),
      ),
    );

    await _sendFind(tester);

    expect(searches, isEmpty);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('search actions stay beside the field while actions hide', (
    tester,
  ) async {
    await tester.pumpWidget(
      TestApp(
        wrapInProviderScope: true,
        child: _page(
          onSearch: (_) {},
          actions: const [Text('page action')],
          searchActions: [
            IconButtonData(
              glyph: AppGlyphs.add,
              onPressed: () {},
              tooltip: 'search action',
            ),
          ],
        ),
      ),
    );
    expect(find.text('page action'), findsOneWidget);
    expect(find.byTooltip('search action'), findsNothing);

    await tester.tap(find.byGlyph(AppGlyphs.search));
    await tester.pumpAndSettle();

    expect(find.text('page action'), findsNothing);
    expect(find.byTooltip('search action'), findsOneWidget);
  });
}
