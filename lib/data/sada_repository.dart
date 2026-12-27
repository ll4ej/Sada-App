import 'dart:math';
import 'dart:convert';
import '../domain/comment.dart';
import '../domain/post.dart';
import '../domain/sada_wire_codec.dart';
import '../domain/sada_relay_policy.dart';
import 'sada_local_store.dart';

/// Application-facing operations for the local-only MVP.
class SadaRepository {
  SadaRepository(this._store);
  final SadaLocalStore _store;
  final Random _random = Random.secure();

  String _newId(String prefix) {
    final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
    final encoded = base64UrlEncode(bytes).replaceAll('=', '');
    return '$prefix-$encoded';
  }

  Future<SadaPost?> createPost(String text) async {
    final normalized = text.trim();
    if (normalized.isEmpty || normalized.length > 2000) return null;
    final now = DateTime.now().toUtc();
    final post = SadaPost(
      id: _newId('p'),
      authorToken: await _store.getOrCreateAuthorToken(),
      text: normalized,
      createdAt: now,
      expiresAt: now.add(const Duration(hours: 24)),
      hopCount: 0,
      maxHops: 8,
    );
    return await _store.savePost(post, outboundFrame: SadaWireCodec.encodePost(post)) ? post : null;
  }

  Future<SadaComment?> createComment({required String postId, required String text}) async {
    final normalized = text.trim();
    if (normalized.isEmpty || normalized.length > 1000) return null;
    final comment = SadaComment(
      id: _newId('c'),
      postId: postId,
      authorToken: await _store.getOrCreateAuthorToken(),
      text: normalized,
      createdAt: DateTime.now().toUtc(),
    );
    final parent = await _store.getPost(postId);
    if (parent == null || parent.isExpired) return null;
    final canReachPeers = SadaRelayPolicy.shouldRelayComment(comment, parent);
    final frame = canReachPeers ? SadaWireCodec.encodeComment(comment) : null;
    return await _store.saveComment(comment, outboundFrame: frame) ? comment : null;
  }

  Future<List<SadaPost>> loadFeed() async {
    await _store.purgeExpired();
    return _store.getFeed();
  }

  Future<List<SadaComment>> loadThread(String postId) => _store.getComments(postId);
}
