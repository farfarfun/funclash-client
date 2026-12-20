import 'dart:io';

import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

final _log = Logger('options');

class BuildConfig {
  const BuildConfig({
    required this.coreDir,
    required this.coreName,
    required this.outputDir,
    required this.helperDir,
    required this.helperName,
  });

  final String coreDir;
  final String coreName;
  final String outputDir;
  final String helperDir;
  final String helperName;

  static const _defaults = BuildConfig(
    coreDir: 'core',
    coreName: 'FunClashCore',
    outputDir: 'libclash',
    helperDir: 'platform/services/helper',
    helperName: 'FunClashHelperService',
  );

  static BuildConfig load({required String rootDir}) {
    final file = File(p.join(rootDir, 'tool', 'build_config.yaml'));
    if (!file.existsSync()) {
      _log.fine('No tool/build_config.yaml found, using defaults');
      return _defaults;
    }
    final yaml = loadYaml(file.readAsStringSync()) as YamlMap?;
    if (yaml == null) return _defaults;
    return BuildConfig(
      coreDir: yaml['core_dir'] as String? ?? _defaults.coreDir,
      coreName: yaml['core_name'] as String? ?? _defaults.coreName,
      outputDir: yaml['output_dir'] as String? ?? _defaults.outputDir,
      helperDir: yaml['helper_dir'] as String? ?? _defaults.helperDir,
      helperName: yaml['helper_name'] as String? ?? _defaults.helperName,
    );
  }

  Map<String, String> toFingerprintMap() => {
    'core_dir': coreDir,
    'core_name': coreName,
    'output_dir': outputDir,
    'helper_dir': helperDir,
    'helper_name': helperName,
  };
}
