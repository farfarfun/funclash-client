import 'dart:io';

import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

import 'build_cache.dart';
import 'fingerprint.dart';
import 'options.dart';
import 'target.dart';
import 'util.dart';

final _log = Logger('rust_builder');

class RustBuilder {
  RustBuilder({
    required this.rootDir,
    required this.config,
    required this.cache,
    required this.notice,
    this.harnessInputs = const [],
  });

  final String rootDir;
  final BuildConfig config;
  final BuildCache cache;
  final BuildNotice notice;
  final List<String> harnessInputs;

  String get _outputPath => p.join(rootDir, config.outputDir);

  Future<BuildExecution> build(Target target, {String? coreSha256}) async {
    final helper = coreSha256 != null;
    final crate = p.join(rootDir, helper ? config.helperDir : config.coreDir);
    final name = helper ? 'helper' : 'funclash-core';
    final triple = target.rustTriple;
    final args = [
      'build',
      '--locked',
      '--bin',
      name,
      '--target-dir',
      p.join(crate, 'target'),
      '--target',
      triple,
      if (helper && target.os == 'windows') ...[
        '--features',
        'windows-service',
      ],
      '--release',
    ];
    final env = <String, String>{
      if (!helper) 'CARGO_PROFILE_RELEASE_STRIP': 'symbols',
      if (helper) ...{
        'CORE_SHA256': coreSha256,
        'CORE_NAME': '${config.coreName}${target.executableExtension}',
      },
    };
    if (target.os == 'darwin') {
      final sdk = runCommand('xcrun', ['--sdk', 'macosx', '--show-sdk-path']);
      final root = (sdk.stdout as String).trim();
      env['SDKROOT'] = root;
      env['MACOSX_DEPLOYMENT_TARGET'] =
          Platform.environment['MACOSX_DEPLOYMENT_TARGET'] ?? '12.0';
      for (final key in ['CFLAGS', 'CXXFLAGS']) {
        final flags = Platform.environment[key] ?? '';
        env[key] = '$flags -isysroot $root'.trim();
      }
    }

    final srcPath = p.join(
      crate,
      'target',
      triple,
      'release',
      '$name${target.executableExtension}',
    );
    final destDir = p.join(_outputPath, target.platformDir);
    final destPath = p.join(
      destDir,
      '${helper ? config.helperName : config.coreName}${target.executableExtension}',
    );
    return cache.run(
      key: '${target.platformDir}-${target.architecture}-$name-release',
      fingerprint: () => _calculateFingerprint(
        target: target,
        crate: crate,
        coreSha256: coreSha256,
        args: args,
        environment: env,
      ),
      primaryOutput: destPath,
      notice: notice,
      build: () async {
        _log.info('Building $name: $target');

        await runCommandStream(
          'cargo',
          args,
          workingDirectory: crate,
          environment: env,
        );

        ensureDir(destDir);
        copyFile(srcPath, destPath);

        _log.info('Built: $destPath');
        return [destPath];
      },
    );
  }

  Future<Fingerprint> _calculateFingerprint({
    required Target target,
    required String? coreSha256,
    required String crate,
    required List<String> args,
    required Map<String, String> environment,
  }) async {
    final builder = FingerprintBuilder(rootDir: rootDir)
      ..addValue('cache_schema', BuildCache.schemaVersion)
      ..addValue('kind', p.basename(crate))
      ..addValue('target', {
        'os': target.os,
        'architecture': target.architecture,
      })
      ..addValue('arguments', args)
      ..addValue('core_sha256', coreSha256)
      ..addValue('environment', {..._rustEnvironment(), ...environment})
      ..addValue('config', config.toFingerprintMap());

    final cargoVersion = runCommand('cargo', [
      '--version',
    ], workingDirectory: crate);
    builder.addValue('cargo_version', (cargoVersion.stdout as String).trim());
    final rustVersion = runCommand('rustc', ['-Vv'], workingDirectory: crate);
    builder.addValue('rustc_version', (rustVersion.stdout as String).trim());

    final inputs = collectFiles(
      crate,
      include: (file) =>
          file.endsWith('.rs') ||
          file.endsWith('.toml') ||
          file.endsWith('.lock') ||
          file.endsWith('.md'),
      excludedDirectories: const {'target', '.git', '.idea'},
    )..addAll(harnessInputs);
    if (p.basename(crate) == 'core') {
      for (final module in ['common', 'native', 'profile']) {
        inputs.addAll(collectFiles(
          p.join(rootDir, '..', 'funclash-api', module),
          include: (file) => file.endsWith('.rs') || file.endsWith('.toml'),
          excludedDirectories: const {'target', '.git'},
        ));
      }
    }
    builder.addFiles(inputs);
    return builder.finishWithInputs();
  }

  Map<String, String> _rustEnvironment() {
    const exactKeys = {
      'CARGO_BUILD_TARGET',
      'CARGO_ENCODED_RUSTFLAGS',
      'RUSTFLAGS',
      'RUSTUP_TOOLCHAIN',
      'RUSTC_WRAPPER',
      'RUSTC_WORKSPACE_WRAPPER',
    };
    final values = <String, String>{};
    final entries = Platform.environment.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    for (final entry in entries) {
      if (exactKeys.contains(entry.key) ||
          entry.key.startsWith('CARGO_PROFILE_') ||
          entry.key.startsWith('CARGO_TARGET_')) {
        values[entry.key] = entry.value;
      }
    }
    return values;
  }
}
