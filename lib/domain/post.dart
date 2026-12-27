/// A text-only post exchanged by Sada peers.
///
/// The local author token is a random installation-scoped identifier. It must
/// never be rendered in the UI or treated as a verified real-world identity.
class SadaPost {
  const SadaPost({
    required this.id,
    required this.authorToken,
    required this.text,
    required this.createdAt,
    required this.expiresAt,
    required this.hopCount,
    required this.maxHops,
  });

  final String id;
  final String authorToken;
  final String text;
  final DateTime createdAt;
  final DateTime expiresAt;
  final int hopCount;
  final int maxHops;

  bool get isExpired => isExpiredAt(DateTime.now().toUtc());

  bool isExpiredAt(DateTime instant) =>
      !instant.toUtc().isBefore(expiresAt.toUtc());

  bool get canRelay => !isExpired && hopCount < maxHops;

  SadaPost forwarded() => SadaPost(
        id: id,
        authorToken: authorToken,
        text: text,
        createdAt: createdAt,
        expiresAt: expiresAt,
        hopCount: hopCount + 1,
        maxHops: maxHops,
      );

  Map<String, Object?> toJson() => {
        'v': 1,
        'id': id,
        'author_token': authorToken,
        'kind': 'text',
        'text': text,
        'created_at': createdAt.toUtc().toIso8601String(),
        'expires_at': expiresAt.toUtc().toIso8601String(),
        'hop_count': hopCount,
        'max_hops': maxHops,
      };

  factory SadaPost.fromJson(Map<String, Object?> json) {
    if (json['v'] != 1 || json['kind'] != 'text') {
      throw const FormatException('Unsupported Sada post format');
    }
    final text = json['text'];
    if (text is! String || text.trim().isEmpty || text.length > 2000) {
      throw const FormatException('Invalid post text');
    }
    final hopCount = json['hop_count'];
    final maxHops = json['max_hops'];
    if (hopCount is! int || maxHops is! int ||
        hopCount < 0 || maxHops < 1 || hopCount > maxHops) {
      throw const FormatException('Invalid relay limits');
    }
    return SadaPost(
      id: _requiredPostString(json, 'id'),
      authorToken: _requiredPostString(json, 'author_token'),
      text: text,
      createdAt: DateTime.parse(_requiredPostString(json, 'created_at')).toUtc(),
      expiresAt: DateTime.parse(_requiredPostString(json, 'expires_at')).toUtc(),
      hopCount: hopCount,
      maxHops: maxHops,
    );
  }
}

String _requiredPostString(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is! String || value.isEmpty) {
    throw FormatException('Missing or invalid $key');
  }
  return value;
}
