# Sada architecture

## Shared application layer

Flutter/Dart owns the UI, domain models, local persistence, wire codec, and
relay policy. The same protocol contract is used by iOS and Android.

## Transport boundary

`lib/transport/sada_transport.dart` defines the platform-neutral adapter
contract. The native adapters expose bounded characteristic-value fragments through
Flutter platform channels. The Dart adapter reassembles complete frames per
peer before exposing them to the relay engine.

- iOS: CoreBluetooth central and peripheral managers in Swift.
- Android: BluetoothLeScanner, BluetoothLeAdvertiser, GATT client and GATT
  server in Kotlin.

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

The shared engine is connected to the Dart BLE transport. Native discovery,
advertising, GATT connections, and fragment exchange are implemented in the
platform adapters. Background execution and end-to-end relay still require
physical-device verification.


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
becomes reachable. The app starts nearby mode on launch, reports when it is
waiting for nearby devices, and exposes a control to stop or restart the radio.

The adapter's successful `broadcast` completion must mean the frame has been
accepted for transmission to currently reachable peers; it must not claim
delivery to every device. Mesh propagation still depends on each receiving
device's own relay engine.
