import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';

import '../domain/sada_ble_fragment.dart';
import 'sada_transport.dart';

/// Bridges the shared Sada relay engine to native CoreBluetooth / Android BLE.
///
/// Native adapters exchange characteristic-value fragments only. Complete
/// frames are reconstructed here before being exposed to SadaRelayEngine.
class SadaPlatformBleTransport implements SadaTransport {
  SadaPlatformBleTransport({
    Random? random,
    this.initialPacketSize = 20,
  })  : _random = random ?? Random.secure(),
        _packetSize = initialPacketSize;

  static const MethodChannel _methods = MethodChannel('sada/ble/methods');
  static const EventChannel _nativeEvents = EventChannel('sada/ble/events');

  final Random _random;
  final int initialPacketSize;
  final StreamController<SadaTransportEvent> _events =
      StreamController<SadaTransportEvent>.broadcast();
  final Map<String, SadaBleReassembler> _reassemblers = {};
  final Map<String, int> _peerPacketSizes = {};
  StreamSubscription<dynamic>? _nativeSubscription;
  Timer? _expiryTimer;
  int _packetSize;
  bool _started = false;

  @override
  Stream<SadaTransportEvent> get events => _events.stream;

  @override
  Future<void> start() async {
    if (_started) return;
    await _nativeSubscription?.cancel();
    _nativeSubscription = null;
    _nativeSubscription = _nativeEvents.receiveBroadcastStream().listen(
      _handleNativeEvent,
      onError: (Object error, StackTrace stack) {
        _events.addError(error, stack);
      },
    );
    try {
      final result = await _methods.invokeMapMethod<String, dynamic>('start');
      final negotiated = result?['maxPacketSize'];
      if (negotiated is int && negotiated > SadaBleFragmenter.headerBytes) {
        _packetSize = negotiated.clamp(
          SadaBleFragmenter.headerBytes + 1,
          SadaBleFragmenter.maxPacketBytes,
        ).toInt();
      }
      _expiryTimer = Timer.periodic(const Duration(seconds: 5), (_) {
        for (final reassembler in _reassemblers.values) {
          reassembler.expireStaleTransfers();
        }
      });
      _started = true;
    } catch (_) {
      await _nativeSubscription?.cancel();
      _nativeSubscription = null;
      try {
        await _methods.invokeMethod<void>('stop');
      } on Object {
        // Preserve the original startup error if native cleanup also fails.
      }
      rethrow;
    }
  }

  @override
  Future<void> broadcast(List<int> encodedFrame) async {
    if (!_started) {
      throw StateError('Sada BLE transport is not started');
    }
    final transferId = _random.nextInt(0x100000000);
    final packets = SadaBleFragmenter.fragment(
      encodedFrame,
      transferId: transferId,
      maxPacketSize: _packetSize,
    );
    await _methods.invokeMethod<void>('broadcast', {
      'packets': packets.map((packet) => packet.toList(growable: false)).toList(),
    });
  }

  void _handleNativeEvent(dynamic raw) {
    if (raw is! Map) return;
    final kind = raw['kind'];
    final peerId = raw['peerId']?.toString() ?? 'unknown';
    if (kind == 'error') {
      _started = false;
      _events.add(SadaTransportError(raw['message']?.toString() ?? 'Bluetooth transport failed'));
      unawaited(_stopAfterNativeError());
      return;
    }
    if (kind == 'peer') {
      _events.add(SadaPeerChanged(
        peerId: peerId,
        isReachable: raw['reachable'] == true,
      ));
      if (raw['reachable'] != true) {
        _reassemblers.remove(peerId);
        _peerPacketSizes.remove(peerId);
        _recalculatePacketSize();
      }
      return;
    }
    if (kind == 'mtu') {
      final size = raw['maxPacketSize'];
      if (size is int && size > SadaBleFragmenter.headerBytes) {
        _peerPacketSizes[peerId] = size.clamp(
          SadaBleFragmenter.headerBytes + 1,
          SadaBleFragmenter.maxPacketBytes,
        ).toInt();
        _recalculatePacketSize();
      }
      return;
    }
    if (kind != 'fragment') return;
    final values = raw['bytes'];
    if (values is! List || values.any((value) => value is! int)) return;
    try {
      final reassembler = _reassemblers.putIfAbsent(
        peerId,
        SadaBleReassembler.new,
      );
      final frame = reassembler.add(values.cast<int>());
      if (frame != null) {
        _events.add(SadaFrameReceived(frame));
      }
    } on FormatException {
      // Ignore malformed or conflicting fragments from a nearby device.
    }
  }

  Future<void> _stopAfterNativeError() async {
    try {
      await _methods.invokeMethod<void>('stop');
    } on Object {
      // The original platform error is already exposed through the event stream.
    }
  }

  void _recalculatePacketSize() {
    _packetSize = _peerPacketSizes.isEmpty
        ? initialPacketSize
        : _peerPacketSizes.values.reduce(min);
  }

  @override
  Future<void> stop() async {
    if (!_started && _nativeSubscription == null) return;
    _started = false;
    _expiryTimer?.cancel();
    _expiryTimer = null;
    await _nativeSubscription?.cancel();
    _nativeSubscription = null;
    await _methods.invokeMethod<void>('stop');
    _reassemblers.clear();
    _peerPacketSizes.clear();
    _packetSize = initialPacketSize;
  }

  Future<void> dispose() async {
    await stop();
    await _events.close();
  }
}
