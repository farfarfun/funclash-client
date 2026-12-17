# FunClash Controller

This standalone Flutter controller is based on the FunClash 1.2.0 source snapshot at
`1016934b2954fae146374f971d1d5c4501c09715`, derived from [FlClash](https://github.com/chen08209/FlClash).
It retains the [GNU GPL v3](LICENSE). Changes by farfarfun on 2026-12-17 adapt the original Flutter pages to the public FunClash protocol v2.

The controller connects to a separately installed host at `/bridge`. It contains no FunRoute library, native build hooks or embedded proxy process. The host owns subscriptions, routing, credentials and VPN permissions.
