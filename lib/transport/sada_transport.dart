import 'dart:async';

/// A platform adapter boundary for the shared Sada protocol.
///
/// Implementations belong in platform-specific code (CoreBluetooth on iOS,
/// Android Bluetooth APIs on Android). This interface deliberately contains
/// no simulated transport and makes no promise of background delivery.
abstract interface class SadaTransport {
  Stream<SadaTransportEvent> get events;

  Future<void> start();

  Future<void> broadcast(List<int> encodedFrame);

  Future<void> stop();
}

sealed class SadaTransportEvent {
  const SadaTransportEvent();
}

/// A complete protocol frame received from a nearby peer.
///
/// The adapter must enforce its own radio-level limits and pass only one
/// complete, bounded Sada frame to the shared protocol layer.
final class SadaFrameReceived extends SadaTransportEvent {
  const SadaFrameReceived(this.bytes);

  final List<int> bytes;
}

/// Indicates that a nearby peer became reachable or unreachable.
/// Peer identifiers are ephemeral transport identifiers, not user identities.
final class SadaPeerChanged extends SadaTransportEvent {
  const SadaPeerChanged({
    required this.peerId,
    required this.isReachable,
  });

  final String peerId;
  final bool isReachable;
}


/// A platform BLE failure that requires the nearby mode to be restarted.
final class SadaTransportError extends SadaTransportEvent {
  const SadaTransportError(this.message);

  final String message;
}
