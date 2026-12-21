# FunClash Client

[Download the stable release](https://github.com/farfarfun/funclash/releases/latest) · [Build and release guide](https://github.com/farfarfun/funclash-dev/blob/master/docs/funroute-private.md)

The native application lives here. The source tree starts from the integrated v3.0.2 application. Changes to the UI, embedded remote panel and platform services go directly into the files below.

| Area | Source |
| --- | --- |
| Flutter app and built-in Web panel | `lib/main.dart`, `web/`, `tool/build_panel.dart` |
| Embedded multi-device management | `lib/views/controller.dart`, `controller/lib/controller.dart`, `controller/lib/remote/` |
| Core host and helper | `core/`, `platform/services/helper/` |
| Platform projects and plugins | `android/`, `linux/`, `macos/`, `windows/`, `plugins/` |
| Localization | `lib/l10n/arb/` and `controller/lib/l10n/arb/` |

Use the [workspace](https://github.com/farfarfun/funclash-dev) to dispatch the [native workflow](.github/workflows/native-build.yaml). It runs code generation in both Flutter packages. UI tests use public sources only. Packaging also uses the workspace revisions of the shared routing module and private FunRoute engine. Enable stable builds through the release target.

The [MIT grant for original contributions](LICENSE) covers independently licensable work by farfarfun. The native project as a whole retains its [GPLv3 license](https://github.com/farfarfun/funclash-dev/blob/feature/next/licenses/GPL-3.0.txt). The embedded controller retains its [MIT license](controller/LICENSE) and [upstream notice](controller/NOTICE). Third-party components and assets retain their own licenses.
