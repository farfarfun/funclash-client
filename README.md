# FunClash Client

The [standalone controller](controller/) adapts the original FunClash 1.2.0 UI, derived from [FlClash](https://github.com/concord-net/FlClash), to the public protocol v2. It builds separately and uses the [MIT License](controller/LICENSE). Third-party components retain their own licenses.

## Integrated application

The root Flutter package uses the [MIT License](LICENSE). It provides the integrated application and Web panel for managing one or more FunClash hosts.

| Directory | Responsibility |
| --- | --- |
| `lib/remote` | Parse management links, authenticate each WebSocket and keep requests, state and traffic separate per device |
| `lib/views` | Manage devices, subscriptions, proxy selection, traffic and WebDAV from a single interface |
| `lib/core` | Connect to a bundled desktop process or request the Android VPN host over a platform channel |
| `lib/l10n/arb` | English, Simplified Chinese, Japanese and Russian source catalogs for Flutter localization |
| `web` | Browser entry point for a static Web deployment |
| `test` | Endpoint validation, command encoding and concurrent device sessions |

Web clients use the token in the page URL fragment. Native clients also support certificate fingerprints in private management links. Android and macOS keep remote links and local service keys in secure storage. Forgetting removes a saved link on that controller. Owners issue and revoke individual links. Timeouts retry with exponential backoff up to 32 seconds. Rejection and a changed certificate stop retries. Verify the replacement fingerprint before adding the new link.

The Web panel and remote controllers work without a local Rust service. Set the Dart build flag `FUNCLASH_LOCAL=false` for a native controller. Integrated desktop builds expect a sibling `funclash-cli managed` executable. Integrated Android builds expect a `funclash/host` method channel.

The [assembly repository](https://github.com/farfarfun/funclash) supplies platform hosts and packaging. The [development workspace](https://github.com/farfarfun/funclash-dev) pins the component revisions and runs CI. The integrated package does not import the standalone controller.
