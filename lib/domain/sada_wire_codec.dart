import 'dart:convert';
import 'dart:typed_data';
import 'comment.dart';
import 'post.dart';

/// Versioned UTF-8 JSON frames shared by iOS and Android transport adapters.
/// Keep the ceiling conservative for BLE; adapters may fragment larger frames.
class SadaWireCodec {
  SadaWireCodec._();
  static const int maxFrameBytes = 16 * 1024;

  static Uint8List encodePost(SadaPost post) => _encode(post.toJson());
  static Uint8List encodeComment(SadaComment comment) => _encode(comment.toJson());

  /// Returns the validated message kind from a bounded JSON frame.
  static String decodeKind(List<int> bytes) {
    final kind = _decode(bytes)['kind'];
    if (kind == 'text' || kind == 'comment') return kind as String;
    throw const FormatException('Unknown Sada frame kind');
  }

  static SadaPost decodePost(List<int> bytes) {
    final json = _decode(bytes);
    if (json['kind'] != 'text') throw const FormatException('Frame is not a post');
    return SadaPost.fromJson(json);
  }

  static SadaComment decodeComment(List<int> bytes) {
    final json = _decode(bytes);
    if (json['kind'] != 'comment') throw const FormatException('Frame is not a comment');
    return SadaComment.fromJson(json);
  }

  static Uint8List _encode(Map<String, Object?> value) {
    final bytes = utf8.encode(jsonEncode(value));
    if (bytes.length > maxFrameBytes) throw const FormatException('Sada frame exceeds size limit');
    return Uint8List.fromList(bytes);
  }

  static Map<String, Object?> _decode(List<int> bytes) {
    if (bytes.isEmpty || bytes.length > maxFrameBytes) throw const FormatException('Invalid Sada frame size');
    final decoded = jsonDecode(utf8.decode(bytes));
    if (decoded is! Map<String, dynamic>) throw const FormatException('Invalid Sada frame envelope');
    return Map<String, Object?>.from(decoded);
  }
}
