import 'dart:async';

import '../data/sada_local_store.dart';
import '../domain/comment.dart';
import '../domain/post.dart';
import '../domain/sada_relay_policy.dart';
import '../domain/sada_wire_codec.dart';
import 'sada_transport.dart';

/// Connects a platform transport to local persistence and relay policy.

class SadaRelayEngine {
  SadaRelayEngine({required this.transport, required this.store});

  final SadaTransport transport;
  final SadaLocalStore store;
  StreamSubscription<SadaTransportEvent>? _subscription;
  final StreamController<void> _changes = StreamController<void>.broadcast();
  bool _started = false;
  String? _lastError;
  bool _flushing = false;
  bool _flushAgain = false;

  Stream<void> get changes => _changes.stream;
  bool get isStarted => _started;
  String? get lastError => _lastError;

  Future<void> start() async {
    if (_started) return;
    await _subscription?.cancel();
    _subscription = null;
    _started = true;
    _lastError = null;
    _subscription = transport.events.listen(_onEvent, onError: (Object error) {
      _lastError = error.toString();
      _started = false;
      _changes.add(null);
    });
    try {
      await transport.start();
      await _flushOutbound();
    } catch (error) {
      await _subscription?.cancel();
      _subscription = null;
      _started = false;
      _lastError = error.toString();
      rethrow;
    }
  }

  Future<void> _onEvent(SadaTransportEvent event) async {
    try {
      if (event is SadaFrameReceived) {
        await handleFrame(event.bytes);
      } else if (event is SadaPeerChanged && event.isReachable) {
        await _flushOutbound();
      } else if (event is SadaTransportError) {
        _started = false;
        _lastError = event.message;
        _changes.add(null);
      }
    } on Object {
      // Keep a transient store/transport failure from breaking peer listening.
    }
  }

  /// Validates, deduplicates, persists, then forwards a received frame.
  /// Malformed or unsupported frames are ignored without disrupting scanning.
  Future<void> handleFrame(List<int> bytes) async {
    try {
      if (bytes.isEmpty || bytes.length > SadaWireCodec.maxFrameBytes) return;
      // Decode before trusting any field from a radio peer.
      final kind = SadaWireCodec.decodeKind(bytes);
      if (kind == 'text') {
        final post = SadaWireCodec.decodePost(bytes);
        if (await store.hasSeen(post.id)) return;
        final queued = await store.getPendingComments(post.id);
        final forwarded = SadaRelayPolicy.forwardPost(post);
        if (!await store.savePost(
          post,
          outboundFrame: forwarded == null ? null : SadaWireCodec.encodePost(forwarded),
        )) {
          return;
        }
        for (final comment in queued) {
          await _relayComment(comment, post);
        }
        _changes.add(null);
      } else if (kind == 'comment') {
        final comment = SadaWireCodec.decodeComment(bytes);
        if (await store.hasSeen(comment.id)) return;
        final parent = await store.getPost(comment.postId);
        final forwarded = parent == null ? null : SadaRelayPolicy.forwardComment(comment, parent);
        if (!await store.saveComment(
          comment,
          outboundFrame: forwarded == null ? null : SadaWireCodec.encodeComment(forwarded),
        )) {
          return;
        }
        if (parent != null) _changes.add(null);
      }
      await _flushOutbound();
    } on FormatException {
      // Invalid frames are deliberately dropped.
    } on Object {
      // A malformed peer frame must not terminate the event subscription.
    }
  }

  Future<void> _relayComment(SadaComment comment, SadaPost parent) async {
    final forwarded = SadaRelayPolicy.forwardComment(comment, parent);
    if (forwarded != null) {
      await store.enqueueOutbound('comment:${comment.id}', SadaWireCodec.encodeComment(forwarded));
    }
  }

  /// Sends queued frames in order and removes each only after the adapter
  /// confirms broadcast. Failed frames remain durable for the next start/event.
  Future<void> _flushOutbound() async {
    if (_flushing) {
      _flushAgain = true;
      return;
    }
    _flushing = true;
    try {
      do {
        _flushAgain = false;
        final queued = await store.getPendingOutbound();
        for (final item in queued) {
          try {
            await transport.broadcast(item.value);
            await store.removePendingOutbound(item.key);
          } on Object {
            return;
          }
        }
      } while (_flushAgain);
    } finally {
      _flushing = false;
    }
  }

  /// Flush locally-created messages after a composer saves a new message.
  Future<void> flushPending() => _flushOutbound();

  Future<void> stop() async {
    if (!_started && _subscription == null) return;
    _started = false;
    await _subscription?.cancel();
    _subscription = null;
    await transport.stop();
  }

  Future<void> dispose() async {
    await stop();
    await _changes.close();
  }
}
