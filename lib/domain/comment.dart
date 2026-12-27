/// A comment's visible number is scoped to one post only.
/// It is not a public username and must be recalculated independently per post.
class SadaComment {
  const SadaComment({
    required this.id,
    required this.postId,
    required this.authorToken,
    required this.sequence,
    required this.text,
    required this.createdAt,
  });

  final String id;
  final String postId;
  final String authorToken;
  final int sequence;
  final String text;
  final DateTime createdAt;

  String get visibleLabel => sequence.toString();
}
