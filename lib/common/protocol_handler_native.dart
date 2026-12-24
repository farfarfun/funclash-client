import 'dart:io';

import 'package:win32_registry/win32_registry.dart';

import 'print.dart';
import 'protocol.dart';

class Protocol {
  static Protocol? _instance;

  Protocol._internal();

  factory Protocol() {
    _instance ??= Protocol._internal();
    return _instance!;
  }

  void register(String scheme) {
    final plan = ProtocolRegistrationPlan(
      scheme: scheme,
      executable: Platform.resolvedExecutable,
    );
    final regKey = CURRENT_USER.create(plan.protocolKey);
    try {
      regKey.setValue(
        plan.protocolValueName,
        RegistryValue.string(plan.protocolValue),
      );
      final commandKey = regKey.create(plan.commandKey);
      try {
        commandKey.setValue('', RegistryValue.string(plan.command));
      } finally {
        commandKey.close();
      }
    } finally {
      regKey.close();
    }
  }

  Future<String?> _bundleIcon(String applications, String executable) async {
    final icon = File('${File(executable).parent.path}/data/flutter_assets/assets/images/icon.png');
    if (!await icon.exists()) return null;
    const id = '${LinuxProtocolRegistrationPlan.appId}.desktop';
    final dirs = Platform.environment['XDG_DATA_DIRS'] ?? '/usr/local/share:/usr/share';
    for (final dir in dirs.split(':')) {
      if (await File('$dir/applications/$id').exists()) return null;
    }
    final entry = File('$applications/$id');
    if (await Link(entry.path).exists()) return null;
    if (await entry.exists() && !(await entry.readAsLines()).contains(LinuxProtocolRegistrationPlan.marker)) {
      return null;
    }
    return icon.path;
  }

  Future<void> registerLinux(List<String> schemes) async {
    final env = Platform.environment;
    final home = env['HOME'];
    if (home == null || home.isEmpty) {
      return;
    }
    final dataHome = env['XDG_DATA_HOME'];
    final applications = '${dataHome?.isNotEmpty == true ? dataHome : '$home/.local/share'}/applications';
    final executable = env['APPIMAGE'] ?? Platform.resolvedExecutable;
    if (executable.contains(RegExp(r'[\r\n]'))) return;
    try {
      final plan = LinuxProtocolRegistrationPlan(
        schemes: schemes,
        executable: executable,
        applicationsDir: applications,
        icon: env['APPIMAGE'] == null ? await _bundleIcon(applications, executable) : null,
      );
      final file = File(plan.desktopPath);
      await file.parent.create(recursive: true);
      await file.writeAsString(plan.desktopEntry);
      final result = await Process.run('xdg-mime', plan.xdgMimeArguments);
      if (result.exitCode != 0) {
        commonPrint.log('xdg-mime default failed: ${result.stderr}'.trim());
      }
    } catch (e) {
      commonPrint.log('linux protocol registration failed: $e');
    }
  }
}

final protocol = Protocol();
