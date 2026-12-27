import 'dart:typed_data';

import 'sada_wire_codec.dart';

/// Splits one bounded Sada JSON frame into BLE GATT characteristic values.
///
/// Header (11 bytes): magic(2), version(1), transfer id(4), index(2), count(2).
/// The caller supplies the maximum characteristic-value size negotiated with
/// the peer (normally ATT MTU minus the 3-byte ATT header).
class SadaBleFragmenter {
  SadaBleFragmenter._();

  static const int headerBytes = 11;
  static const int maxPacketBytes = 512;
  static const int _magic0 = 0x53;
  static const int _magic1 = 0x44;
  static const int _version = 1;

  static List<Uint8List> fragment(
    List<int> frame, {
    required int transferId,
    required int maxPacketSize,
  }) {
    if (frame.isEmpty || frame.length > SadaWireCodec.maxFrameBytes) {
      throw const FormatException('Invalid Sada frame size');
    }
    if (transferId < 0 || transferId > 0xffffffff) {
      throw const FormatException('Invalid BLE transfer id');
    }
    if (maxPacketSize <= headerBytes || maxPacketSize > maxPacketBytes) {
      throw const FormatException('Invalid BLE packet size');
    }

    final chunkSize = maxPacketSize - headerBytes;
    final count = (frame.length + chunkSize - 1) ~/ chunkSize;
    if (count > 0xffff) {
      throw const FormatException('Too many BLE fragments');
    }

    final packets = <Uint8List>[];
    for (var index = 0; index < count; index++) {
      final start = index * chunkSize;
      final end = (start + chunkSize < frame.length)
          ? start + chunkSize
          : frame.length;
      final packet = Uint8List(headerBytes + end - start);
      packet[0] = _magic0;
      packet[1] = _magic1;
      packet[2] = _version;
      packet[3] = (transferId >> 24) & 0xff;
      packet[4] = (transferId >> 16) & 0xff;
      packet[5] = (transferId >> 8) & 0xff;
      packet[6] = transferId & 0xff;
      packet[7] = (index >> 8) & 0xff;
      packet[8] = index & 0xff;
      packet[9] = (count >> 8) & 0xff;
      packet[10] = count & 0xff;
      packet.setRange(headerBytes, packet.length, frame, start);
      packets.add(packet);
    }
    return List.unmodifiable(packets);
  }
}

/// Reassembles out-of-order BLE fragments, with bounded concurrent memory.
class SadaBleReassembler {
  SadaBleReassembler({
    this.maxConcurrentTransfers = 4,
    this.assemblyTimeout = const Duration(seconds: 30),
    DateTime Function()? clock,
  })  : _clock = clock ?? DateTime.now,
        assert(maxConcurrentTransfers > 0),
        assert(assemblyTimeout > Duration.zero);

  final int maxConcurrentTransfers;
  final Duration assemblyTimeout;
  final DateTime Function() _clock;
  final Map<int, _SadaBleAssembly> _assemblies = {};

  /// Returns a complete Sada frame once all fragments arrive; otherwise null.
  Uint8List? add(List<int> packet) {
    expireStaleTransfers();
    if (packet.length <= SadaBleFragmenter.headerBytes ||
        packet.length > SadaBleFragmenter.maxPacketBytes ||
        packet[0] != 0x53 ||
        packet[1] != 0x44 ||
        packet[2] != 1) {
      throw const FormatException('Invalid Sada BLE fragment header');
    }

    final transferId = (packet[3] << 24) |
        (packet[4] << 16) |
        (packet[5] << 8) |
        packet[6];
    final index = (packet[7] << 8) | packet[8];
    final count = (packet[9] << 8) | packet[10];
    if (count == 0 || count > SadaWireCodec.maxFrameBytes || index >= count) {
      throw const FormatException('Invalid Sada BLE fragment sequence');
    }

    var assembly = _assemblies[transferId];
    if (assembly == null) {
      if (_assemblies.length >= maxConcurrentTransfers) {
        throw const FormatException('Too many concurrent BLE transfers');
      }
      if (maxConcurrentTransfers <= 0) {
        throw const FormatException('Concurrent BLE transfers are disabled');
      }
      assembly = _SadaBleAssembly(count, _clock());
      _assemblies[transferId] = assembly;
    } else if (assembly.count != count) {
      _assemblies.remove(transferId);
      throw const FormatException('Inconsistent Sada BLE fragment count');
    }

    final payload = Uint8List.fromList(packet.sublist(SadaBleFragmenter.headerBytes));
    final previous = assembly.parts[index];
    if (previous != null) {
      if (!_sameBytes(previous, payload)) {
        _assemblies.remove(transferId);
        throw const FormatException('Conflicting duplicate BLE fragment');
      }
      return null;
    }

    assembly.parts[index] = payload;
    assembly.received++;
    assembly.totalBytes += payload.length;
    if (assembly.totalBytes > SadaWireCodec.maxFrameBytes) {
      _assemblies.remove(transferId);
      throw const FormatException('Reassembled Sada frame is too large');
    }
    if (assembly.received != assembly.count) return null;

    final result = Uint8List(assembly.totalBytes);
    var offset = 0;
    for (var partIndex = 0; partIndex < assembly.count; partIndex++) {
      final part = assembly.parts[partIndex];
      if (part == null) return null;
      result.setRange(offset, offset + part.length, part);
      offset += part.length;
    }
    _assemblies.remove(transferId);
    return result;
  }

  /// Drops incomplete transfers older than [assemblyTimeout].
  ///
  /// Call this periodically while connected; [add] also performs cleanup.
  int expireStaleTransfers() {
    final cutoff = _clock().subtract(assemblyTimeout);
    final expired = _assemblies.entries
        .where((entry) => !entry.value.createdAt.isAfter(cutoff))
        .map((entry) => entry.key)
        .toList(growable: false);
    for (final transferId in expired) {
      _assemblies.remove(transferId);
    }
    return expired.length;
  }

  void discard(int transferId) => _assemblies.remove(transferId);

  static bool _sameBytes(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

class _SadaBleAssembly {
  _SadaBleAssembly(this.count, this.createdAt)
      : parts = List<Uint8List?>.filled(count, null);

  final int count;
  final DateTime createdAt;
  final List<Uint8List?> parts;
  int received = 0;
  int totalBytes = 0;
}
