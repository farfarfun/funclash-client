import 'dart:io';

import 'package:funclash/common/common.dart';
import 'package:funclash/common/theme.dart';
import 'package:funclash/l10n/l10n.dart';
import 'package:funclash/models/models.dart';
import 'package:funclash/providers/providers.dart';
import 'package:funclash/state.dart';
import 'package:funclash/views/profiles/edit.dart';
import 'package:funclash/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

class _FakePathProvider extends PathProviderPlatform {
  final String root;

  _FakePathProvider(this.root);

  @override
  Future<String?> getTemporaryPath() async => root;

  @override
  Future<String?> getApplicationSupportPath() async => root;

  @override
  Future<String?> getApplicationCachePath() async => root;
}

/// The edit page disposes the profile by scheduling an auto-apply; keep that a
/// no-op so the setup machinery never runs in a widget test.
class _NoopSetupAction extends SetupAction {
  @override
  void autoApplyProfile() {}
}

class _RecordingProfilesAction extends ProfilesAction {
  final put = <Profile>[];

  @override
  Future<void> putProfile(Profile profile) async => put.add(profile);
}

Profile _urlProfile() =>
    Profile.normal(label: 'test', url: 'https://example.com/sub');

/// Pumps [EditProfileView] inside a page route (as `showExtend` does), with an
/// outside focus node so escape behavior can be asserted.
Future<FocusNode> pumpEditProfile(
  WidgetTester tester, {
  Profile? profile,
  List<Override> overrides = const [],
}) async {
  tester.view.physicalSize = const Size(900, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final container = ProviderContainer(
    overrides: [
      setupActionProvider.overrideWith(() => _NoopSetupAction()),
      ...overrides,
    ],
  );
  addTearDown(container.dispose);
  // Unmount the widget tree before the container is disposed so State.dispose
  // (which reads a provider) runs against a live container. Teardowns run LIFO,
  // so this must be registered after `container.dispose`.
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
  });
  globalState.container = container;
  container.read(viewSizeProvider.notifier).value = const Size(900, 800);

  final outsideFocus = FocusNode();
  addTearDown(outsideFocus.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        navigatorKey: globalState.navigatorKey,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.delegate.supportedLocales,
        builder: (context, child) {
          globalState.measure = Measure.of(context, 1);
          globalState.theme = CommonTheme.of(context, 1);
          return child!;
        },
        home: Scaffold(
          body: Column(
            children: [
              Focus(focusNode: outsideFocus, child: const SizedBox()),
              Expanded(
                child: Navigator(
                  pages: [
                    MaterialPage(
                      child: Builder(
                        builder: (context) => Scaffold(
                          body: EditProfileView(
                            context: context,
                            profile: profile ?? _urlProfile(),
                          ),
                        ),
                      ),
                    ),
                  ],
                  onDidRemovePage: (_) {},
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();

  outsideFocus.requestFocus();
  await tester.pump();
  return outsideFocus;
}

bool _isInAppBar() {
  final context = FocusManager.instance.primaryFocus?.context;
  return context?.findAncestorWidgetOfExactType<AppBar>() != null;
}

bool _isTextFieldFocused() {
  final context = FocusManager.instance.primaryFocus?.context;
  return context?.findAncestorWidgetOfExactType<EditableText>() != null;
}

void main() {
  late Directory tempDir;
  late Profile downloaded;

  setUpAll(() async {
    tempDir = Directory.systemTemp.createTempSync('edit_profile_focus_test');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    // A path resolved inside one test's fake zone never wakes a later test.
    await appPath.dataDir.future;
    downloaded = _urlProfile();
    File(await downloaded.path)
      ..createSync(recursive: true)
      ..writeAsStringSync('');
  });

  tearDownAll(() {
    try {
      tempDir.deleteSync(recursive: true);
    } catch (_) {}
  });

  testWidgets('tabbing into the edit page reaches the form past its bar', (
    tester,
  ) async {
    final outsideFocus = await pumpEditProfile(tester);
    expect(FocusManager.instance.primaryFocus, outsideFocus);

    for (var i = 0; i < 4 && !_isTextFieldFocused(); i++) {
      if (i > 0) {
        expect(_isInAppBar(), isTrue);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    expect(_isTextFieldFocused(), isTrue);
    expect(find.byType(FloatingActionButton), findsNothing);
    expect(find.byTooltip('Save'), findsOneWidget);
  });

  testWidgets('a custom profile edits only its name', (tester) async {
    final action = _RecordingProfilesAction();
    final profile = Profile.custom(label: 'Mine');
    await pumpEditProfile(
      tester,
      profile: profile,
      overrides: [profilesActionProvider.overrideWith(() => action)],
    );

    expect(find.byType(TextFormField), findsOneWidget);
    expect(find.text(currentAppLocalizations.autoUpdate), findsNothing);

    await tester.enterText(
      find.widgetWithText(TextFormField, currentAppLocalizations.name),
      'Renamed',
    );
    await tester.tap(find.byTooltip(currentAppLocalizations.save));
    await tester.pumpAndSettle();

    expect(action.put.single, profile.copyWith(label: 'Renamed'));
  });

  testWidgets(
    'airport URL is optional, validated, and saved with the profile',
    (tester) async {
      final action = _RecordingProfilesAction();
      await pumpEditProfile(
        tester,
        profile: downloaded,
        overrides: [profilesActionProvider.overrideWith(() => action)],
      );
      final field = find.widgetWithText(
        TextFormField,
        currentAppLocalizations.airportUrl,
      );
      expect(field, findsOneWidget);

      await tester.enterText(field, 'ftp://airport.example');
      await tester.tap(find.byTooltip(currentAppLocalizations.save));
      await tester.pump();
      expect(
        find.text(currentAppLocalizations.airportUrlInvalidValidationDesc),
        findsOneWidget,
      );
      expect(action.put, isEmpty);

      await tester.enterText(field, 'https://airport.example');
      await tester.tap(find.byTooltip(currentAppLocalizations.save));
      await tester.pumpAndSettle();
      expect(action.put.single.airportUrl, 'https://airport.example');
    },
  );

  testWidgets(
    'the profile file row shows its size and update time without chips',
    (tester) async {
      await pumpEditProfile(tester, profile: downloaded);
      final row = await _settleFileRow(tester);

      expect(row, findsOneWidget);
      expect(
        find.descendant(of: row, matching: find.byType(LastUpdateTimeText)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row, matching: find.text(0.traffic.show)),
        findsOneWidget,
      );
      expect(find.byType(MetaChip), findsNothing);
    },
  );

  testWidgets('a profile whose file has not downloaded yet keeps the row', (
    tester,
  ) async {
    await pumpEditProfile(tester);
    final row = await _settleFileRow(tester);

    expect(row, findsOneWidget);
    expect(
      find.descendant(
        of: row,
        matching: find.text(currentAppLocalizations.unknown),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: row, matching: find.text(0.traffic.show)),
      findsOneWidget,
    );
  });
}

/// The row arrives after a file read, which a widget test only lets through
/// while the clock is handed back to the real one.
Future<Finder> _settleFileRow(WidgetTester tester) async {
  final row = find.widgetWithText(
    DecorationListItem,
    currentAppLocalizations.profile,
  );
  for (var i = 0; i < 20 && row.evaluate().isEmpty; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 400));
  }
  return row;
}
