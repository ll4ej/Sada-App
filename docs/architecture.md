# Sada architecture

## Shared application layer

Flutter/Dart owns the UI, domain models, local persistence, wire codec, and
relay policy. The same protocol contract is used by iOS and Android.

## Transport boundary

`lib/transport/sada_transport.dart` defines the platform-neutral adapter
contract. It is only an interface: no BLE implementation is present yet.
Platform adapters must emit complete bounded frames and broadcast encoded
frames without changing immutable message fields.

- iOS: a CoreBluetooth adapter in Swift, exposed to Flutter through a platform
  channel or a carefully selected plugin. Background behavior must be tested
  on physical devices and cannot be assumed to run continuously.
- Android: a Kotlin BLE adapter with explicit permission and lifecycle handling.
  Background operation also requires device-level testing and may vary by OS
  version and manufacturer.

## Relay invariants

1. Validate a received frame before storing it.
2. Deduplicate by immutable message ID.
3. Persist before scheduling relay.
4. Apply `SadaRelayPolicy` to posts and comments.
5. Increment hop_count exactly once in the forwarded copy.
6. Preserve message ID, author token, content, and original timestamps.
7. Do not relay expired posts or comments without a valid parent post.

## Offline-first constraint

The peer network has no central server. Local SQLite is the durable store on
each device; radio peers exchange frames directly. No backend is required for
core discovery, feed, comments, or relay.

## Current limitation

The native folders are generated Flutter scaffolding only. They do not provide
BLE discovery, advertising, connections, or mesh forwarding until concrete
native adapters and device tests are implemented.
