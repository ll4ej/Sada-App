# Native BLE adapter contract v1

## Shared GATT identifiers

Both platforms expose the same BLE GATT service and writable characteristic:

- Service: `7b7e0001-6f4a-4c2d-9a11-534144410001`
- Characteristic: `7b7e0002-6f4a-4c2d-9a11-534144410001`

Each device acts as both a GATT peripheral (advertises the service and accepts
writes) and a GATT central (scans for the service, connects, and writes). This
allows Android-to-iOS and iOS-to-Android links to use the same service.

The characteristic accepts one fragment packet from
`docs/ble-transport-v1.md` per write. A native adapter must never interpret
the fragment payload as a complete post or comment. Flutter reassembles
fragments per peer and passes only complete bounded frames to the relay engine.

## Flutter channel contract

- Method channel: `sada/ble/methods`
- Event channel: `sada/ble/events`
- `start`: requests/validates platform permissions, starts scanning and
  advertising, and returns `{maxPacketSize: 20}` as the safe initial value.
- `broadcast`: accepts `{packets: [[byte, ...], ...]}` and completes after
  characteristic writes to currently connected peers have completed.
- `stop`: stops scanning/advertising and closes active GATT connections.

Native events:

- `{kind: peer, peerId: string, reachable: bool}`
- `{kind: mtu, peerId: string, maxPacketSize: int}`
- `{kind: fragment, peerId: string, bytes: [int, ...]}`
- `{kind: error, message: string}`

Peer IDs are transient Bluetooth identifiers and must never be presented as
user identities. The Dart adapter tracks the smallest negotiated packet size
among reachable peers so a single broadcast batch fits every current link.

## Platform implementation

### Android

`MainActivity.kt` opens a GATT server, advertises the service UUID, scans for
other Sada services, connects as a GATT client, negotiates MTU, and serializes
writes per peer. Runtime permissions are declared in the manifest and requested
when nearby mode starts. Legacy Android versions also require location
permission for BLE scanning.

### iOS

`AppDelegate.swift` hosts a CoreBluetooth central and peripheral manager,
advertises and scans the same service, accepts characteristic writes, and
serializes outgoing writes per peer. Bluetooth usage descriptions and the
`bluetooth-central` / `bluetooth-peripheral` background modes are declared.

## Important limits and verification

This is an initial native adapter implementation, not yet a verified mesh
network. A successful GATT write confirms the remote GATT stack accepted that
write; it does not prove that the receiving Flutter process persisted the
complete message. The relay outbox therefore remains retryable and deduplication
remains mandatory.

BLE discovery and transfers must be tested on physical Android and iOS devices.
Android background execution may require a user-visible foreground service
for dependable long-running operation; that service is not included yet.
CoreBluetooth background modes permit certain BLE events while iOS suspends an
app, but do not guarantee continuous execution, and force-quitting the app
prevents normal background relaunch. Multi-hop behavior, simultaneous peer
connections, reconnect behavior, MTU negotiation, packet loss, and battery
impact are still open device-test items.

No central server is involved in discovery or message relay.


## Disconnect and shutdown behavior

When a peer disconnects, the native adapter fails every queued fragment batch for that peer instead of silently dropping its write queue. Stopping nearby mode also fails any outstanding batches. The Dart relay engine therefore retains its durable outbound frames for a later retry rather than waiting indefinitely on a native broadcast call.
