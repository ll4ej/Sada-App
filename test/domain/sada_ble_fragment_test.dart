import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sada/domain/sada_ble_fragment.dart';

void main() {
  test('reassembles a frame when fragments arrive out of order', () {
    final original = Uint8List.fromList(List<int>.generate(700, (i) => i % 251));
    final packets = SadaBleFragmenter.fragment(
      original,
      transferId: 0x1234abcd,
      maxPacketSize: 64,
    );
    final receiver = SadaBleReassembler();
    Uint8List? result;
    for (final packet in packets.reversed) {
      result = receiver.add(packet) ?? result;
    }
    expect(result, orderedEquals(original));
  });

  test('accepts identical duplicate fragments without corrupting transfer', () {
    final original = Uint8List.fromList(List<int>.generate(90, (i) => i));
    final packets = SadaBleFragmenter.fragment(
      original,
      transferId: 7,
      maxPacketSize: 32,
    );
    final receiver = SadaBleReassembler();
    expect(receiver.add(packets.first), isNull);
    expect(receiver.add(packets.first), isNull);
    Uint8List? result;
    for (final packet in packets.skip(1)) {
      result = receiver.add(packet) ?? result;
    }
    expect(result, orderedEquals(original));
  });

  test('rejects malformed fragments and impossible transfer ids', () {
    final receiver = SadaBleReassembler();
    expect(() => receiver.add([1, 2, 3]), throwsFormatException);
    expect(
      () => receiver.add([0x53, 0x44, 1, 0, 0, 0, 1, 0, 0, 0xff, 0xff, 9]),
      throwsFormatException,
    );
    expect(
      () => SadaBleFragmenter.fragment([1], transferId: -1, maxPacketSize: 20),
      throwsFormatException,
    );
    expect(
      () => SadaBleFragmenter.fragment([1], transferId: 1, maxPacketSize: 11),
      throwsFormatException,
    );
  });

  test('expires incomplete transfers after their timeout', () {
    var now = DateTime.utc(2026, 12, 27);
    final packets = SadaBleFragmenter.fragment(
      List<int>.filled(40, 3),
      transferId: 99,
      maxPacketSize: 20,
    );
    final receiver = SadaBleReassembler(
      assemblyTimeout: const Duration(seconds: 5),
      clock: () => now,
    );
    expect(receiver.add(packets.first), isNull);
    now = now.add(const Duration(seconds: 6));
    expect(receiver.expireStaleTransfers(), 1);
    expect(receiver.expireStaleTransfers(), 0);
    // The expired transfer ID can be reused for a fresh attempt.
    expect(receiver.add(packets.first), isNull);
  });

  test('bounds the number of concurrent transfers', () {
    final packetsA = SadaBleFragmenter.fragment(
      List<int>.filled(30, 1),
      transferId: 1,
      maxPacketSize: 20,
    );
    final packetsB = SadaBleFragmenter.fragment(
      List<int>.filled(30, 2),
      transferId: 2,
      maxPacketSize: 20,
    );
    final receiver = SadaBleReassembler(maxConcurrentTransfers: 1);
    expect(receiver.add(packetsA.first), isNull);
    expect(() => receiver.add(packetsB.first), throwsFormatException);
  });
}
