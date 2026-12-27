import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:sada/domain/comment.dart';
import 'package:sada/domain/post.dart';
import 'package:sada/domain/sada_wire_codec.dart';

void main() {
  final now = DateTime.utc(2026, 12, 27);
  test('encodes and decodes a post frame', () {
    final post = SadaPost(id: 'p1', authorToken: 'token', text: 'مرحبا', createdAt: now, expiresAt: now.add(const Duration(hours: 1)), hopCount: 0, maxHops: 8);
    expect(SadaWireCodec.decodePost(SadaWireCodec.encodePost(post)).text, 'مرحبا');
  });

  test('encodes and decodes a comment frame', () {
    final comment = SadaComment(id: 'c1', postId: 'p1', authorToken: 'token', text: 'أهلاً', createdAt: now);
    expect(SadaWireCodec.decodeComment(SadaWireCodec.encodeComment(comment)).text, 'أهلاً');
  });

  test('detects frame kind regardless of JSON whitespace or key order', () {
    expect(SadaWireCodec.decodeKind(utf8.encode('{ "text":"x", "kind" : "comment", "v":1 }')), 'comment');
    expect(() => SadaWireCodec.decodeKind(utf8.encode('{ "kind":"unknown" }')), throwsFormatException);
  });

  test('rejects wrong message kind and oversized frames', () {
    final comment = SadaComment(id: 'c1', postId: 'p1', authorToken: 'token', text: 'تعليق', createdAt: now);
    expect(() => SadaWireCodec.decodePost(SadaWireCodec.encodeComment(comment)), throwsFormatException);
    expect(() => SadaWireCodec.decodeComment(List<int>.filled(SadaWireCodec.maxFrameBytes + 1, 32)), throwsFormatException);
    expect(() => SadaWireCodec.decodePost(utf8.encode('[]')), throwsFormatException);
  });
}
