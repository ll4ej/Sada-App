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

## Native BLE adapter status

The first Android and iOS native BLE adapters are now implemented behind the
same Flutter method/event channel contract. Both devices advertise and scan
the same GATT service, exchange bounded BLE fragments, and report peer and MTU
events to the shared Dart transport. The Dart adapter reassembles complete
frames per peer before passing them to the relay engine.

This is an initial implementation, not a verified production mesh. Physical
device testing is still required for cross-platform discovery, GATT writes,
reconnection, background behavior, multi-hop propagation, and battery impact.
Android foreground-service support for dependable long-running background
operation is not included. iOS background BLE modes do not guarantee
continuous execution and do not overcome force-quit behavior.


## Shared relay engine

`lib/transport/sada_relay_engine.dart` now connects the transport event stream
to the shared wire codec, local SQLite store, and relay policy. For each
received frame it validates the JSON envelope, checks the message ID against
the local seen set, persists the original message, then broadcasts a forwarded
copy with one additional hop. Comments received before their parent are held
locally and considered for relay when that parent arrives.

This is still transport-independent orchestration. It does not discover peers,
advertise BLE services, fragment/reassemble BLE packets, or provide background
execution. Those responsibilities remain with the native adapters and must be
verified on physical iOS and Android devices.


## Durable outbound relay queue

The local store schema is version 4 and includes `pending_outbound`.
Locally-authored posts and eligible comments are inserted into this durable
outbox in the same SQLite transaction that stores the original message. Their
first transmitted frame retains hop count zero; each receiving relay node
increments the hop count exactly once in its forwarded copy.

For received posts and comments, the relay engine persists the original
message and its eligible forwarded frame atomically. A forwarded frame is
removed from the queue only after the platform adapter confirms the send.
Failed sends remain queued and are retried when the transport starts or a peer
becomes reachable. The UI still reports content as local-only because no real
platform transport is currently connected to the app.

The adapter's successful `broadcast` completion must mean the frame has been
accepted for transmission to currently reachable peers; it must not claim
delivery to every device. Mesh propagation still depends on each receiving
device's own relay engine.
