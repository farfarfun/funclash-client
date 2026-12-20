import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'application.dart';
import 'bootstrap.dart';
import 'remote/device.dart';

/// The native application owns the directory across visits to the remote panel.
final class ControllerSession {
  Future<ProviderContainer>? _container;

  Future<ProviderContainer> _initialize() async {
    final container = await bootstrap.init(0, embedded: true);
    await devices.initialize();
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
          child: const Application(),
        );
      },
    );
  }
}
