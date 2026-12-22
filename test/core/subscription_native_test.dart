import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:funclash/common/rust_runtime.dart';
import 'package:funclash/core/controller.dart';
import 'package:funclash/core/interface.dart';
import 'package:mocktail/mocktail.dart';
import 'package:yaml/yaml.dart';

import '../plugins/code_forge/support.dart' show initEditorNative;

class _Core extends Mock implements CoreHandlerInterface {}

void main() {
  late _Core core;
  late CoreController controller;
  late File file;
  const links =
      'trojan://p%40ss%22%5C@example.com:443#%E9%A6%99%E6%B8%AF\r\n'
      'ss://YWVzLTEyOC1nY206cGFzcw@[::1]:8388#香港\n';

  setUpAll(initEditorNative);
  setUp(() {
    final dir = Directory.systemTemp.createTempSync('native_subscription');
    addTearDown(() => dir.deleteSync(recursive: true));
    file = File('${dir.path}/profile.yaml');
    core = _Core();
    controller = CoreController.scoped(core);
    when(() => core.validateConfig(file.path)).thenAnswer(
      (_) async => file.readAsStringSync().startsWith('proxies:')
          ? ''
          : 'invalid config',
    );
  });

  test('converts the whole subscription and validates the YAML', () async {
    file.writeAsStringSync(base64Encode(utf8.encode(links)));
    expect(await controller.validateProfile(file.path), '');
    verify(() => core.validateConfig(file.path)).called(2);
    verifyNever(() => core.convertProxies(any()));
    expect(loadYaml(file.readAsStringSync()), {
      'proxies': [
        {
          'type': 'trojan',
          'name': '香港',
          'password': 'p@ss"\\',
          'server': 'example.com',
          'port': '443',
          'udp': true,
          'client-fingerprint': 'chrome',
          'skip-cert-verify': false,
        },
        {
          'type': 'ss',
          'cipher': 'aes-128-gcm',
          'name': '香港-01',
          'password': 'pass',
          'server': '::1',
          'port': '8388',
          'udp': true,
        },
      ],
    });
  });

  test('keeps distinct credentials when numbered names collide', () async {
    file.writeAsStringSync(
      'trojan://first@example.org:443#JP\n'
      'trojan://second@example.org:443#JP-01\n'
      'trojan://third@example.org:443#JP',
    );
    expect(await controller.validateProfile(file.path), '');
    final config = loadYaml(file.readAsStringSync()) as YamlMap;
    final proxies = config['proxies'] as YamlList;
    expect(
      [for (final proxy in proxies) (proxy['name'], proxy['password'])],
      [('JP', 'first'), ('JP-01', 'second'), ('JP-02', 'third')],
    );
  });

  test('forwards final validation errors after conversion', () async {
    file.writeAsStringSync(links);
    when(() => core.validateConfig(file.path)).thenAnswer(
      (_) async => file.readAsStringSync() == links ? 'raw' : 'bad proxy',
    );
    expect(await controller.validateProfile(file.path), 'bad proxy');
    verifyNever(() => core.convertProxies(any()));
  });

  test('keeps URI and legacy VMess types in a mixed subscription', () async {
    final legacy = base64Encode(
      utf8.encode(
        jsonEncode({
          'v': '2',
          'ps': '香港',
          'add': 'ws.example',
          'port': 8443,
          'aid': '64',
          'id': 'u-3',
          'net': 'ws',
          'path': '/ray?ed=2048',
          'host': 'host.example',
          'tls': 'tls',
        }),
      ),
    );
    final mixed =
        '${links}vless://u-1@[::1]:443?security=reality&pbk=pk&sid=0012'
        '&flow=XTLS-RPRX-VISION&packetEncoding=none#香港\n'
        'vmess://u-2@b.example:443?type=grpc&serviceName=one+two%2Bthree'
        '&security=tls&alpn=h2%2Chttp%2F1.1#香港\n'
        'vmess://$legacy';
    file.writeAsStringSync(base64Encode(utf8.encode(mixed)));
    expect(await controller.validateProfile(file.path), '');
    verifyNever(() => core.convertProxies(any()));
    final config = loadYaml(file.readAsStringSync()) as YamlMap;
    final proxies = config['proxies'] as YamlList;
    expect(
      [for (final p in proxies) p['name']],
      ['香港', '香港-01', '香港-02', '香港-03', '香港-04'],
    );
    expect(proxies[2]['reality-opts'], {
      'public-key': 'pk',
      'short-id': '0012',
    });
    expect(proxies[2]['flow'], 'xtls-rprx-vision');
    expect(proxies[2]['xudp'], isNull);
    expect(proxies[3]['client-fingerprint'], 'chrome');
    expect(proxies[3]['alpn'], ['h2', 'http/1.1']);
    expect(proxies[3]['grpc-opts'], {'grpc-service-name': 'one two+three'});
    expect(proxies[3]['alterId'], 0);
    expect(proxies[3]['port'], '443');
    expect(proxies[4]['alterId'], '64');
    expect(proxies[4]['port'], 8443);
    expect(proxies[4]['ws-opts'], {
      'headers': {'Host': 'host.example'},
      'path': '/ray',
      'max-early-data': 2048,
      'early-data-header-name': 'Sec-WebSocket-Protocol',
    });
  });

  test('preserves port hopping and protocol-specific credentials', () async {
    const mixed =
        'HY2://u%3an:p%40ss:word@a.example:443,5000-6000/'
        '?obfs=salamander&obfs-password=a%2Bb&insecure=1&up=25+Mbps#Q\n'
        'tuic://id:p%40ss:word@[::1]:8443?congestion_control=bbr'
        '&udp_relay_mode=quic&alpn=h3%2Ch4#Q';
    file.writeAsStringSync(base64Encode(utf8.encode(mixed)));
    expect(await controller.validateProfile(file.path), '');
    verifyNever(() => core.convertProxies(any()));
    final config = loadYaml(file.readAsStringSync()) as YamlMap;
    final proxies = config['proxies'] as YamlList;
    expect(proxies[0]['type'], 'hysteria2');
    expect(proxies[0]['port'], '443');
    expect(proxies[0]['ports'], '443,5000-6000');
    expect(proxies[0]['password'], 'u%3An:p%40ss%3Aword');
    expect(proxies[0]['obfs-password'], 'a+b');
    expect(proxies[0]['up'], '25 Mbps');
    expect(proxies[0]['skip-cert-verify'], isTrue);
    expect(proxies[1], {
      'type': 'tuic',
      'name': 'Q-01',
      'server': '::1',
      'port': '8443',
      'uuid': 'id',
      'password': 'p@ss:word',
      'udp': true,
      'congestion-controller': 'bbr',
      'udp-relay-mode': 'quic',
      'alpn': ['h3', 'h4'],
    });
  });

  test('pasted links follow the manual name and label rules', () async {
    final result = await convertShareLinks(
      links: const [
        'trojan://pass@a.example:443#%20DIRECT%20',
        'ss://aes-128-gcm:p%40ss@b.example:8388#DIRECT',
        'trojan://pass@a.example:443#-01',
        'trojan://pass@a.example:443',
        'vless://u-1@a.example:443?type=http&path=%2Fh2',
        'vmess://u-2@b.example:443#DIRECT',
        'hysteria2://pw@a.example',
        'tuic://token@b.example:443#DIRECT',
      ],
      reserved: const ['DIRECT'],
    );
    final (first, bytes) = result!;
    expect(first, 'DIRECT-01');
    final config = loadYaml(utf8.decode(bytes)) as YamlMap;
    final proxies = config['proxies'] as YamlList;
    expect(
      [for (final proxy in proxies) proxy['name']],
      [
        'DIRECT-01',
        'DIRECT-02',
        'a.example',
        'a.example-01',
        'a.example-02',
        'DIRECT-03',
        'a.example-03',
        'DIRECT-04',
      ],
    );
    expect(proxies[4]['h2-opts'], {'path': '/h2'});
    expect(proxies[5]['cipher'], 'auto');
    expect(proxies[6]['port'], '443');
    expect(proxies[7]['token'], 'token');
  });

  test('hands mixed input to Core unchanged and retains the error', () async {
    const mixed = '${links}trojan://pass@example.com:443?sni=example.org#香港';
    file.writeAsStringSync(mixed);
    when(() => core.convertProxies(file.path)).thenAnswer((_) async {
      expect(file.readAsStringSync(), mixed);
      return [];
    });
    expect(await controller.validateProfile(file.path), 'invalid config');
    verify(() => core.convertProxies(file.path)).called(1);
    expect(file.readAsStringSync(), mixed);
  });
}
