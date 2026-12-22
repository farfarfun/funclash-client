import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:proxy/proxy.dart';
import 'package:proxy/src/linux_proxy.dart';
import 'package:proxy/src/macos_proxy.dart';
import 'package:proxy/src/proxy_command.dart';

void main() {
  test('GNOME preserves an external port and releases its own', () async {
    final proxy = LinuxProxy(commandRunner: ProxyCommandRunner(Process.run));
    Future<String> settings(List<String> args) async {
      final result = await Process.run('gsettings', args);
      expect(result.exitCode, 0);
      return result.stdout.toString().trim();
    }

    const schema = 'org.gnome.system.proxy';
    final home = Platform.environment['HOME'];
    for (final changed in [false, true]) {
      expect(await proxy.start(7890, [], desktop: 'GNOME', homeDir: home), isTrue);
      expect(await settings(['get', schema, 'mode']), "'manual'");
      if (changed) {
        await settings(['set', '$schema.http', 'port', '8080']);
      }
      expect(await proxy.stop(desktop: 'GNOME', homeDir: home), isTrue);
      expect(await settings(['get', schema, 'mode']), changed ? "'manual'" : "'none'");
    }
  }, skip: Platform.environment['FUNCLASH_TEST_GSETTINGS'] != '1');


  test('exit waits for a pending start and blocks queued starts', () async {
    final running = Completer<void>();
    final release = Completer<void>();
    final writes = <String>[];
    final proxy = Proxy(
      executableChecker: (name) async => name == 'gsettings',
      processRunner: (_, args, {runInShell = false}) async {
        if (args.first == 'set' && args[2] == 'mode') {
          if (args.last == 'manual') {
            running.complete();
            await release.future;
          }
          writes.add(args.last);
        }
        return ProcessResult(0, 0, switch (args.last) {
          'mode' => "'manual'",
          'host' => "'127.0.0.1'",
          'port' => '7890',
          _ => '',
        }, '');
      },
    );
    final starting = proxy.startProxy(7890);
    await running.future;
    final closing = proxy.shutdown();
    expect(await proxy.startProxy(7891), isFalse);
    release.complete();
    expect(await starting, isTrue);
    expect(await closing, isTrue);
    expect(writes, ['manual', 'none']);
  }, skip: !Platform.isLinux);


  test('restart releases only an abandoned, matching Linux proxy', () async {
    final listener = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = listener.port;
    List<String>? record;
    final writes = <String>[];
    Proxy session() => Proxy(
      readRecord: () async => record,
      saveRecord: (value) async => record = value,
      executableChecker: (name) async => name == 'gsettings',
      processRunner: (_, args, {runInShell = false}) async {
        if (args.first == 'set') writes.add(args.last);
        return ProcessResult(0, 0, switch (args.last) {
          'mode' => "'manual'",
          'host' => "'127.0.0.1'",
          'port' => '$port',
          _ => '',
        }, '');
      },
    );
    try {
      expect(await session().startProxy(port), isTrue);
      expect(record, ['linux', '$port', 'gnome']);
      writes.clear();
      expect(await session().stopProxy(), isTrue);
      expect(writes, isEmpty);
      expect(record, isNull);
      expect(await session().startProxy(port), isTrue);
    } finally {
      await listener.close();
    }
    writes.clear();
    expect(await session().stopProxy(), isTrue);
    expect(writes, ['none']);
    expect(record, isNull);
  }, skip: !Platform.isLinux);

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
    disabled.clear();
    expect(await proxy.recover(7890, ['Wi-Fi']), isTrue);
    expect(disabled, ['-setsecurewebproxystate', '-setsocksfirewallproxystate']);
  });
}
