# FunClash Client

One Flutter application manages local and remote FunClash hosts on macOS, Android and Web. [Download FunClash](https://github.com/farfarfun/funclash/releases/latest) or open the [workspace guide](https://github.com/farfarfun/funclash-dev#产品组合).

- Desktop starts the bundled CLI over a private pipe. Android starts the VPN service on request. Both return a loopback endpoint to the client.
- Controller builds set `FUNCLASH_LOCAL=false` and omit the bundled service. Web connects to the management link in the current tab.
- In Tools, open Devices to select a host, create or revoke private links, and manage subscriptions or WebDAV across hosts. A device connection stays open when you leave this page. A rejected token or changed certificate stops retries.

The entry point is `lib/main.dart`. Host sessions live in `lib/remote/`, local host adapters in `lib/core/`, and Flutter views in `lib/views/`. The [workspace](https://github.com/farfarfun/funclash-dev) pins the components. GitHub Actions generates localizations and models, tests the client and assembles the products.

The client uses the [MIT License](LICENSE). Preserve its copyright and permission notices. Third-party code, fonts and images retain their own licenses.
