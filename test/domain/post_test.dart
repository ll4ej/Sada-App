import 'package:flutter_test/flutter_test.dart';
import 'package:sada/domain/post.dart';

void main() {
  group('SadaPost', () {
    final post = SadaPost(
      id: 'post-1',
      authorToken: 'local-install-token',
      text: 'Hello nearby',
      createdAt: DateTime.utc(2026, 1, 1),
      expiresAt: DateTime.utc(2026, 1, 2),
      hopCount: 0,
      maxHops: 8,
    );

    test('round-trips the v1 wire fields', () {
      final decoded = SadaPost.fromJson(post.toJson());

      expect(decoded.id, post.id);
      expect(decoded.authorToken, post.authorToken);
      expect(decoded.text, post.text);
      expect(decoded.hopCount, 0);
      expect(decoded.maxHops, 8);
    });

    test('increments hop count without changing message identity', () {
      final forwarded = post.forwarded();

      expect(forwarded.id, post.id);
      expect(forwarded.authorToken, post.authorToken);
      expect(forwarded.hopCount, 1);
    });

    test('rejects unsupported versions', () {
      final json = post.toJson()..['v'] = 99;

      expect(
        () => SadaPost.fromJson(json),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects empty text', () {
      final json = post.toJson()..['text'] = '   ';

      expect(
        () => SadaPost.fromJson(json),
        throwsA(isA<FormatException>()),
      );
    });
  });
}
