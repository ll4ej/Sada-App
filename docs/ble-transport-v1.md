# BLE transport framing v1

This document defines the byte-level fragmentation layer used by both native
adapters. The inner payload is always one complete Sada wire-codec JSON frame;
fragmentation does not modify the JSON or its hop count.

## Characteristic value packet

All integers are unsigned and big-endian.

| Offset | Size | Field |
| --- | ---: | --- |
| 0 | 1 | Magic byte `0x53` (`S`) |
| 1 | 1 | Magic byte `0x44` (`D`) |
| 2 | 1 | Fragment protocol version (`1`) |
| 3 | 4 | Transfer ID |
| 7 | 2 | Zero-based fragment index |
| 9 | 2 | Total fragment count |
| 11 | remaining | Payload bytes |

The characteristic value must not exceed the peer's negotiated maximum write
or notification size. The native adapter supplies that limit to the shared
Dart fragmenter. BLE ATT MTU is not the same as characteristic-value size;
for ordinary ATT writes/notifications the available value size is generally
MTU minus 3 bytes.

## Sender rules

- Send the original encoded frame unchanged through the fragmenter.
- Use a fresh random 32-bit transfer ID for each transfer. Do not reuse an ID
  while another transfer with that ID is active on the same peer connection.
- Send fragments in index order initially; receivers must still accept
  out-of-order fragments and identical retransmissions.
- Do not exceed the Sada wire frame limit (16 KiB) or BLE characteristic value
  limit (512 bytes).
- A successful local GATT write is not proof that the remote app persisted the
  complete Sada message. The adapter must distinguish fragment-write progress
  from complete-frame receipt.

## Receiver rules

- Validate magic, version, packet size, index, and count before allocation.
- Reassemble by transfer ID and fragment index. Reject inconsistent counts
  and conflicting duplicate fragments.
- Bound concurrent reassemblies. The shared implementation defaults to four.
- Deliver only a complete frame to `SadaRelayEngine.handleFrame`; never pass
  partial bytes to the JSON codec.
- Discard incomplete assemblies after a transport-defined timeout or peer
  disconnect by calling `SadaBleReassembler.discard`.

## Current implementation boundary

`lib/domain/sada_ble_fragment.dart` implements packet creation and bounded,
out-of-order reassembly with tests. It is not a BLE radio adapter: native iOS
CoreBluetooth and Android Bluetooth GATT code still needs to negotiate MTU,
send/receive characteristic values, acknowledge transfer completion, and
manage transfer timeouts on real devices.
