/// A comment's visible number is scoped to one post only.
class SadaComment {
  const SadaComment({
    required this.id,
    required this.postId,
    required this.authorToken,
    required this.text,
    required this.createdAt,
    this.hopCount = 0,
    this.maxHops = 8,
  });

  final String id;
  final String postId;
  final String authorToken;
  final String text;
  final DateTime createdAt;
  final int hopCount;
  final int maxHops;

  bool get canRelay => hopCount < maxHops;

  SadaComment forwarded() => SadaComment(
        id: id,
        postId: postId,
        authorToken: authorToken,
        text: text,
        createdAt: createdAt,
        hopCount: hopCount + 1,
        maxHops: maxHops,
      );

  Map<String, Object?> toJson() => {
        'v': 1,
        'kind': 'comment',
        'id': id,
        'post_id': postId,
        'author_token': authorToken,
        'text': text,
        'created_at': createdAt.toUtc().toIso8601String(),
        'hop_count': hopCount,
        'max_hops': maxHops,
      };

  factory SadaComment.fromJson(Map<String, Object?> json) {
    if (json['v'] != 1 || json['kind'] != 'comment') {
      throw const FormatException('Unsupported Sada comment format');
    }
    final text = json['text'];
    if (text is! String || text.trim().isEmpty || text.length > 1000) {
      throw const FormatException('Invalid comment text');
    }
    final hopCount = json['hop_count'] ?? 0;
    final maxHops = json['max_hops'] ?? 8;
    if (hopCount is! int || maxHops is! int ||
        hopCount < 0 || maxHops < 1 || hopCount > maxHops) {
      throw const FormatException('Invalid relay limits');
    }
    return SadaComment(
      id: _requiredCommentString(json, 'id'),
      postId: _requiredCommentString(json, 'post_id'),
      authorToken: _requiredCommentString(json, 'author_token'),
      text: text,
      createdAt: DateTime.parse(_requiredCommentString(json, 'created_at')).toUtc(),
      hopCount: hopCount,
      maxHops: maxHops,
    );
  }
}

String _requiredCommentString(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is! String || value.isEmpty) {
    throw FormatException('Missing or invalid $key');
  }
  return value;
}

/// Stable across peers even when comments arrive in a different order.
/// A late-arriving earlier timestamp can change the displayed sequence.
List<SadaComment> numberComments(Iterable<SadaComment> comments) {
  final sorted = comments.toList()
    ..sort((a, b) {
      final byTime = a.createdAt.toUtc().compareTo(b.createdAt.toUtc());
      return byTime != 0 ? byTime : a.id.compareTo(b.id);
    });
  return List.unmodifiable(sorted);
}
