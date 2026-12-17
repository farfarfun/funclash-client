import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:funclash/remote/device.dart';
import 'package:funclash/remote/endpoint.dart';
import 'package:funclash/remote/protocol.dart';

void main() {
  test(
    'two devices keep traffic, errors and command results separate',
    () async {
      Future<Device> host(bool accept) async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        final endpoint = Endpoint.parse(
          'http://127.0.0.1:${server.port}/#token=test',
        )!;
        server.listen((request) async {
          expect(request.headers.value('origin'), endpoint.name);
          final socket = await WebSocketTransformer.upgrade(request);
          await for (final text in socket) {
            final frame = jsonDecode(text as String) as Json;
            if (frame.containsKey('hello')) {
              expect(frame['hello'], {'protocol': 2, 'token': 'test'});
              socket.add(
                jsonEncode({
                  'welcome': {
                    'protocol': 2,
                    'config': {
                      'service': {'mode': 'rule', 'profiles': []},
                    },
                  },
                }),
              );
            } else if (frame['p']['watchTraffic'] == true) {
              socket.add(
                jsonEncode({
                  'c': 'core',
                  'p': {
                    'traffic': {
                      'rate': {'up': 1, 'down': 2},
                      'total': {'up': 3, 'down': 4},
                    },
                  },
                }),
              );
            } else {
              socket.add(
                jsonEncode({
                  'c': 'core',
                  'p': {
                    'id': frame['p']['id'],
                    if (accept)
                      'result': 3
                    else
                      'error': {'code': 'core_error'},
                  },
                }),
              );
            }
          }
        });
        final device = Device(endpoint);
        addTearDown(device.dispose);
        await device.open();
        return device;
      }

      final devices = await Future.wait([host(true), host(false)]);
      await Future.wait(devices.map((d) => d.run(Command.restore)));
      expect(devices.first.received, 3);
      expect(devices.last.outcome, Outcome.failed);
      expect(devices.first.usage.value?.received, 4);
    },
  );
}
