import 'package:flutter_test/flutter_test.dart';
import 'package:sada/domain/comment.dart';
import 'package:sada/domain/post.dart';
import 'package:sada/domain/sada_relay_policy.dart';

void main() {
  final now = DateTime.utc(2026, 12, 27, 12);
  SadaPost post({int hops = 0, int max = 8, Duration ttl = const Duration(hours: 1)}) =>
      SadaPost(
        id: 'p1',
        authorToken: 'author',
        text: 'hello',
        createdAt: now,
        expiresAt: now.add(ttl),
        hopCount: hops,
        maxHops: max,
      );

  test('forwards a valid post with exactly one additional hop', () {
    final original = post();
    final forwarded = SadaRelayPolicy.forwardPost(original, now: now);
    expect(forwarded, isNotNull);
    expect(forwarded!.hopCount, 1);
    expect(forwarded.id, original.id);
    expect(forwarded.text, original.text);
  });

  test('does not forward expired posts or posts at hop limit', () {
    expect(SadaRelayPolicy.forwardPost(post(ttl: Duration.zero), now: now), isNull);
    expect(SadaRelayPolicy.forwardPost(post(hops: 8), now: now), isNull);
  });

  test('forwards a comment only with its valid matching parent', () {
    final parent = post();
    final comment = SadaComment(
      id: 'c1',
      postId: 'p1',
      authorToken: 'commenter',
      text: 'reply',
      createdAt: now,
    );
    final forwarded = SadaRelayPolicy.forwardComment(comment, parent, now: now);
    expect(forwarded, isNotNull);
    expect(forwarded!.hopCount, 1);
    expect(forwarded.id, comment.id);
  });

  test('blocks comments with wrong, expired, or exhausted parents', () {
    final comment = SadaComment(
      id: 'c1',
      postId: 'p1',
      authorToken: 'commenter',
      text: 'reply',
      createdAt: now,
    );
    expect(SadaRelayPolicy.forwardComment(comment, post(ttl: Duration.zero), now: now), isNull);
    expect(SadaRelayPolicy.forwardComment(comment, post(hops: 8), now: now), isNull);
    expect(SadaRelayPolicy.forwardComment(comment, SadaPost(id: 'other', authorToken: 'author', text: 'hello', createdAt: now, expiresAt: now.add(const Duration(hours: 1)), hopCount: 0, maxHops: 8), now: now), isNull);
  });

  test('comment hop limits survive wire serialization', () {
    final comment = SadaComment(
      id: 'c1',
      postId: 'p1',
      authorToken: 'commenter',
      text: 'reply',
      createdAt: now,
      hopCount: 3,
      maxHops: 5,
    );
    final decoded = SadaComment.fromJson(comment.toJson());
    expect(decoded.hopCount, 3);
    expect(decoded.maxHops, 5);
  });
}
