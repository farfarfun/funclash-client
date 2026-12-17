# FunClash Controller

This standalone Flutter controller is based on the FunClash 1.2.0 source snapshot at
`1016934b2954fae146374f971d1d5c4501c09715`, derived from [FlClash](https://github.com/concord-net/FlClash).
Changes by farfarfun on 2026-12-17 adapt the original Flutter pages to the public FunClash protocol v2.

This version of the controller uses the [MIT License](LICENSE). Include the copyright and permission notices in all copies or substantial portions of the controller. Earlier versions retain their original terms. Third-party code, fonts and icons remain subject to their own licenses and notices.

The controller connects to a separately installed host at `/bridge`. It contains no FunRoute library, native build hooks or embedded proxy process. The host owns subscriptions, routing, credentials and VPN permissions.

## Web preview

In [Actions](https://github.com/farfarfun/funclash-client/actions/workflows/controller.yaml), choose a successful run and download `controller-web`. Extract to an empty directory. Point the host's `FUNCLASH_WEB` at that directory, start `funclash-cli serve` on loopback or `funclash-cli lan <private-ip>` for HTTPS, and open the private management link. Keep the service data and its credentials outside the Web directory. On a LAN, verify the host certificate separately.

Use a dedicated link per controller. Browsers enforce certificate trust and the server checks the origin. To control another host from the same browser, that host must allow the panel origin in `FUNCLASH_PANEL_ORIGINS`. Opening the management link stores its token in session storage for reloads. Close the tab on shared computers. Theme, language, dashboard layout and proxy view preferences use separate local storage. Additional hosts stay connected while the remote panel is open.

The host supplies profiles, route selections, traffic, activity and WebDAV. Private profiles, device TUN, system proxy settings, script editing, raw files and SQLite access are not exposed by protocol 2.2. Use the integrated application for on-device proxy hosting.

## Reproducing the panel

The Web artifact includes the controller's corresponding source in `source.zip`. Use Flutter 3.47.6 in Actions with the following steps from the controller directory.

```sh
flutter pub get --enforce-lockfile
dart run intl_utils:generate
dart run build_runner build
flutter analyze --no-fatal-infos
flutter test
flutter build web --release --no-web-resources-cdn
```

The build uses no access to the private engine repository. The browser test launches an independently downloaded public Linux service in a temporary directory.
