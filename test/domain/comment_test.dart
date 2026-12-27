import 'package:flutter_test/flutter_test.dart';
import 'package:sada/domain/comment.dart';

void main() {
  group('SadaComment', () {
    final comment = SadaComment(id: 'c-1', postId: 'p-1', authorToken: 'install-a', text: 'First reply', createdAt: DateTime.utc(2026, 1, 1));
    test('round-trips the v1 wire format', () {
      final decoded = SadaComment.fromJson(comment.toJson());
      expect(decoded.id, comment.id);
      expect(decoded.postId, comment.postId);
      expect(decoded.text, comment.text);
    });
    test('rejects unsupported versions and empty text', () {
      expect(() => SadaComment.fromJson(comment.toJson()..['v'] = 2), throwsFormatException);
      expect(() => SadaComment.fromJson(comment.toJson()..['text'] = ' '), throwsFormatException);
    });
  });

  test('numbers comments deterministically by UTC time then ID', () {
    final time = DateTime.utc(2026, 4, 1);
    final input = [
      SadaComment(id: 'z', postId: 'p', authorToken: 'b', text: 'B', createdAt: time),
      SadaComment(id: 'a', postId: 'p', authorToken: 'a', text: 'A', createdAt: time),
      SadaComment(id: 'earlier', postId: 'p', authorToken: 'c', text: 'C', createdAt: time.subtract(const Duration(seconds: 1))),
    ];
    expect(numberComments(input).map((item) => item.id), ['earlier', 'a', 'z']);
  });
}
