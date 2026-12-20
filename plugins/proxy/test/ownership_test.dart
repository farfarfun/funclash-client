import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:proxy/src/linux_proxy.dart';
import 'package:proxy/src/macos_proxy.dart';
import 'package:proxy/src/proxy_command.dart';

void main() {
  test('an idle Linux session never disables a pre-existing proxy', () async {
    final proxy = LinuxProxy(
      commandRunner: ProxyCommandRunner((_, args, {runInShell = false}) async {
        fail('unexpected command $args');
      }),
      executableChecker: (_) async => true,
    );
    expect(await proxy.stop(desktop: 'GNOME', homeDir: '/home/test'), isTrue);
  });

  for (final changed in [false, true]) {
    test('Linux cleanup checks whether the endpoint changed: $changed', () async {
      var disabled = false;
      final proxy = LinuxProxy(
        commandRunner: ProxyCommandRunner((_, args, {runInShell = false}) async {
          if (args.last == 'none') disabled = true;
          return ProcessResult(0, 0, switch (args.last) {
            'mode' => "'manual'",
            'host' => "'127.0.0.1'",
            'port' => changed ? '7891' : '7890',
            _ => '',
          }, '');
        }),
        executableChecker: (_) async => true,
      );
      await proxy.start(7890, [], desktop: 'GNOME', homeDir: '/home/test');
      expect(await proxy.stop(desktop: 'GNOME', homeDir: '/home/test'), isTrue);
      expect(disabled, !changed);
    });
  }

  test('macOS leaves a changed proxy and automatic setup untouched', () async {
    final disabled = <String>[];
    final proxy = MacosProxy(
      commandRunner: ProxyCommandRunner((_, args, {runInShell = false}) async {
        if (args.last == 'off') disabled.add(args.first);
        final port = args.first == '-getwebproxy' ? 8888 : 7890;
        return ProcessResult(
          0, 0,
          args.first == '-listallnetworkservices'
              ? 'Wi-Fi\n'
              : 'Enabled: Yes\nServer: 127.0.0.1\nPort: $port\n',
          '',
        );
      }),
    );
    await proxy.start(7890, []);
    expect(await proxy.stop(), isTrue);
    expect(disabled, ['-setsecurewebproxystate', '-setsocksfirewallproxystate']);
  });
}
