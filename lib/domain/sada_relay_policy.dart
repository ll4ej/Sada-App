import 'comment.dart';
import 'post.dart';

/// Transport-independent relay decisions shared by iOS and Android.
///
/// A comment is eligible only while its parent post is still valid. The
/// transport adapter must persist/deduplicate the original message before
/// broadcasting the returned forwarded copy.
class SadaRelayPolicy {
  SadaRelayPolicy._();

  static bool shouldRelayPost(SadaPost post, {DateTime? now}) {
    final instant = (now ?? DateTime.now()).toUtc();
    return !post.isExpiredAt(instant) && post.hopCount < post.maxHops;
  }

  static SadaPost? forwardPost(SadaPost post, {DateTime? now}) {
    if (!shouldRelayPost(post, now: now)) return null;
    return post.forwarded();
  }

  static bool shouldRelayComment(
    SadaComment comment,
    SadaPost parent, {
    DateTime? now,
  }) {
    final instant = (now ?? DateTime.now()).toUtc();
    return !parent.isExpiredAt(instant) &&
        comment.postId == parent.id &&
        comment.hopCount < comment.maxHops &&
        parent.hopCount < parent.maxHops;
  }

  static SadaComment? forwardComment(
    SadaComment comment,
    SadaPost parent, {
    DateTime? now,
  }) {
    if (!shouldRelayComment(comment, parent, now: now)) return null;
    return comment.forwarded();
  }
}
