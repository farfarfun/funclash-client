import 'error.dart';

class Target {
  const Target({required this.os, required this.architecture});

  final String os;
  final String architecture;

  static const macosArm64 = Target(os: 'darwin', architecture: 'arm64');
  static const macosAmd64 = Target(os: 'darwin', architecture: 'amd64');

  static const linuxArm64 = Target(os: 'linux', architecture: 'arm64');
  static const linuxAmd64 = Target(os: 'linux', architecture: 'amd64');

  static const windowsAmd64 = Target(os: 'windows', architecture: 'amd64');
  static const windowsArm64 = Target(os: 'windows', architecture: 'arm64');

  static const all = [
    macosArm64,
    macosAmd64,
    linuxArm64,
    linuxAmd64,
    windowsAmd64,
    windowsArm64,
  ];

  static List<Target> forPlatform(String platform) =>
      all.where((target) => target.platformDir == platform).toList();

  static Target resolve({
    required String platform,
    required String architecture,
  }) {
    for (final target in forPlatform(platform)) {
      if (target.architecture == architecture) return target;
    }
    throw BuildException(
      'No $platform Core target for architecture $architecture',
    );
  }

  bool get hasHelper => os == 'linux' || os == 'windows';

  String get executableExtension => os == 'windows' ? '.exe' : '';

  String get platformDir => os == 'darwin' ? 'macos' : os;

  String get rustTriple {
    final arch = switch (architecture) {
      'amd64' => 'x86_64',
      'arm64' => 'aarch64',
      _ => throw BuildException('No Rust target for $this'),
    };
    return switch (os) {
      'windows' => '$arch-pc-windows-msvc',
      'darwin' => '$arch-apple-darwin',
      'linux' => '$arch-unknown-linux-gnu',
      _ => throw BuildException('No Rust target for $this'),
    };
  }

  @override
  String toString() => '$os/$architecture';
}
