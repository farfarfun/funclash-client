import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'bootstrap.dart';
import 'l10n/l10n.dart';
import 'manager/locale_manager.dart';
import 'manager/status_manager.dart';
import 'manager/theme_manager.dart';
import 'remote/device.dart';
import 'remote/home.dart';
import 'state.dart';
import 'widgets/keyboard_inset_hold.dart';

/// The native application owns the directory across visits to the remote panel.
final class ControllerSession {
  Future<ProviderContainer>? _container;

  Future<ProviderContainer> _initialize() async {
    final container = await bootstrap.init(0, embedded: true);
    unawaited(devices.initialize());
    return container;
  }

  Future<ProviderContainer> get ready => _container ??= _initialize();

  void dispose() {
    final container = _container;
    if (container == null) return;
    unawaited(
      container.then((value) {
        devices.dispose();
        value.dispose();
      }, onError: (Object _) {}),
    );
  }
}

final controllerSession = ControllerSession();

class EmbeddedController extends StatelessWidget {
  const EmbeddedController({super.key, required this.unavailable});

  final Widget unavailable;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: controllerSession.ready,
      builder: (context, snapshot) {
        if (snapshot.hasError) return unavailable;
        final container = snapshot.data;
        if (container == null) {
          return const Center(child: CircularProgressIndicator());
        }
        return UncontrolledProviderScope(
          container: container,
          child: Localizations.override(
            context: context,
            delegates: const [AppLocalizations.delegate],
            child: LocaleManager(
              child: StatusManager(
                child: ThemeManager(
                  inheritAppearance: true,
                  child: NavigatorPopHandler<Object?>(
                    onPopWithResult: (_) {
                      unawaited(
                        globalState.navigatorKey.currentState?.maybePop(),
                      );
                    },
                    child: Navigator(
                      key: globalState.navigatorKey,
                      onGenerateRoute: (settings) => MaterialPageRoute<void>(
                        settings: settings,
                        builder: (_) => const KeyboardInsetHold(
                          child: ServiceHome(),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
