import 'dart:convert';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import '../domain/comment.dart';
import '../domain/post.dart';
import 'dart:math';
import 'dart:convert' as convert;

/// Device-local SQLite persistence. This class never connects to a server.
class SadaLocalStore {
  SadaLocalStore._(this._database);
  final Database _database;

  static Future<SadaLocalStore> open({String name = 'sada_v1.db'}) async {
    final root = await getDatabasesPath();
    final db = await openDatabase(p.join(root, name), version: 4, onCreate: (db, version) async {
      await db.execute('CREATE TABLE posts (id TEXT PRIMARY KEY, payload TEXT NOT NULL, created_at TEXT NOT NULL, expires_at TEXT NOT NULL)');
      await db.execute('CREATE TABLE comments (id TEXT PRIMARY KEY, post_id TEXT NOT NULL, payload TEXT NOT NULL, created_at TEXT NOT NULL)');
      await db.execute('CREATE INDEX comments_post_idx ON comments(post_id)');
      await db.execute('CREATE TABLE seen_messages (id TEXT PRIMARY KEY, first_seen_at TEXT NOT NULL)');
      await db.execute('CREATE TABLE app_meta (key TEXT PRIMARY KEY, value TEXT NOT NULL)');
      await db.execute('CREATE TABLE pending_comments (id TEXT PRIMARY KEY, post_id TEXT NOT NULL, payload TEXT NOT NULL, created_at TEXT NOT NULL)');
      await db.execute('CREATE TABLE pending_outbound (id TEXT PRIMARY KEY, frame TEXT NOT NULL, queued_at TEXT NOT NULL)');
    }, onUpgrade: (db, oldVersion, newVersion) async {
      if (oldVersion < 2) {
        await db.execute('CREATE TABLE app_meta (key TEXT PRIMARY KEY, value TEXT NOT NULL)');
      }
      if (oldVersion < 3) {
        await db.execute('CREATE TABLE pending_comments (id TEXT PRIMARY KEY, post_id TEXT NOT NULL, payload TEXT NOT NULL, created_at TEXT NOT NULL)');
      }
      if (oldVersion < 4) {
        await db.execute('CREATE TABLE pending_outbound (id TEXT PRIMARY KEY, frame TEXT NOT NULL, queued_at TEXT NOT NULL)');
      }
    });
    return SadaLocalStore._(db);
  }

  Future<bool> savePost(SadaPost post, {List<int>? outboundFrame}) async {
    if (post.isExpired || post.text.trim().isEmpty || post.text.length > 2000) return false;
    return _database.transaction((txn) async {
      final inserted = await txn.insert('posts', {'id': post.id, 'payload': jsonEncode(post.toJson()), 'created_at': post.createdAt.toUtc().toIso8601String(), 'expires_at': post.expiresAt.toUtc().toIso8601String()}, conflictAlgorithm: ConflictAlgorithm.ignore);
      if (inserted == 0) return false;
      await txn.rawInsert('INSERT OR IGNORE INTO comments (id, post_id, payload, created_at) SELECT id, post_id, payload, created_at FROM pending_comments WHERE post_id = ?', [post.id]);
      await txn.delete('pending_comments', where: 'post_id = ?', whereArgs: [post.id]);
      await txn.insert('seen_messages', {'id': post.id, 'first_seen_at': DateTime.now().toUtc().toIso8601String()}, conflictAlgorithm: ConflictAlgorithm.ignore);
      if (outboundFrame != null) {
        await txn.insert('pending_outbound', {
          'id': 'post:${post.id}',
          'frame': base64Encode(outboundFrame),
          'queued_at': DateTime.now().toUtc().toIso8601String(),
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      return true;
    });
  }

  Future<bool> saveComment(SadaComment comment, {List<int>? outboundFrame}) async {
    if (comment.text.trim().isEmpty || comment.text.length > 1000) return false;
    return _database.transaction((txn) async {
      final parent = await txn.query('posts', columns: ['id'], where: 'id = ?', whereArgs: [comment.postId], limit: 1);
      final table = parent.isEmpty ? 'pending_comments' : 'comments';
      final inserted = await txn.insert(table, {'id': comment.id, 'post_id': comment.postId, 'payload': jsonEncode(comment.toJson()), 'created_at': comment.createdAt.toUtc().toIso8601String()}, conflictAlgorithm: ConflictAlgorithm.ignore);
      if (inserted == 0) return false;
      await txn.insert('seen_messages', {'id': comment.id, 'first_seen_at': DateTime.now().toUtc().toIso8601String()}, conflictAlgorithm: ConflictAlgorithm.ignore);
      if (outboundFrame != null) {
        await txn.insert('pending_outbound', {
          'id': 'comment:${comment.id}',
          'frame': base64Encode(outboundFrame),
          'queued_at': DateTime.now().toUtc().toIso8601String(),
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      return true;
    });
  }

  Future<List<SadaPost>> getFeed({int limit = 100}) async {
    final rows = await _database.query('posts', orderBy: 'created_at DESC', limit: limit.clamp(1, 500).toInt());
    return rows.map((row) => SadaPost.fromJson(jsonDecode(row['payload']! as String) as Map<String, Object?>)).where((post) => !post.isExpired).toList(growable: false);
  }

  Future<List<SadaComment>> getComments(String postId) async {
    final rows = await _database.query('comments', where: 'post_id = ?', whereArgs: [postId]);
    return numberComments(rows.map((row) => SadaComment.fromJson(jsonDecode(row['payload']! as String) as Map<String, Object?>)));
  }

  /// Fetch a stored parent post for validating comment relay.
  Future<SadaPost?> getPost(String postId) async {
    final rows = await _database.query('posts', where: 'id = ?', whereArgs: [postId], limit: 1);
    if (rows.isEmpty) return null;
    return SadaPost.fromJson(jsonDecode(rows.first['payload']! as String) as Map<String, Object?>);
  }

  /// Read comments queued before their parent post arrived.
  Future<List<SadaComment>> getPendingComments(String postId) async {
    final rows = await _database.query('pending_comments', where: 'post_id = ?', whereArgs: [postId]);
    return numberComments(rows.map((row) => SadaComment.fromJson(jsonDecode(row['payload']! as String) as Map<String, Object?>)));
  }

  Future<bool> hasSeen(String messageId) async {
    final rows = await _database.query('seen_messages', columns: ['id'], where: 'id = ?', whereArgs: [messageId], limit: 1);
    return rows.isNotEmpty;
  }

  Future<void> purgeExpired() async {
    final now = DateTime.now().toUtc().toIso8601String();
    await _database.transaction((txn) async {
      final expired = await txn.query('posts', columns: ['id'], where: 'expires_at <= ?', whereArgs: [now]);
      for (final row in expired) { await txn.delete('comments', where: 'post_id = ?', whereArgs: [row['id']]); }
      await txn.delete('posts', where: 'expires_at <= ?', whereArgs: [now]);
      await txn.delete('pending_comments', where: 'created_at < ?', whereArgs: [DateTime.now().toUtc().subtract(const Duration(days: 30)).toIso8601String()]);
      await txn.delete('seen_messages', where: 'first_seen_at < ?', whereArgs: [DateTime.now().toUtc().subtract(const Duration(days: 30)).toIso8601String()]);
      await txn.delete('pending_outbound', where: 'queued_at < ?', whereArgs: [DateTime.now().toUtc().subtract(const Duration(days: 30)).toIso8601String()]);
    });
  }


  /// Persist a frame before attempting radio transmission so temporary
  /// disconnections do not lose a relay after the message is marked as seen.
  Future<void> enqueueOutbound(String id, List<int> frame) async {
    await _database.insert('pending_outbound', {
      'id': id,
      'frame': base64Encode(frame),
      'queued_at': DateTime.now().toUtc().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  Future<List<MapEntry<String, List<int>>>> getPendingOutbound({int limit = 100}) async {
    final rows = await _database.query('pending_outbound', orderBy: 'queued_at ASC', limit: limit.clamp(1, 500).toInt());
    return rows.map((row) => MapEntry(
      row['id']! as String,
      base64Decode(row['frame']! as String),
    )).toList(growable: false);
  }

  Future<void> removePendingOutbound(String id) async {
    await _database.delete('pending_outbound', where: 'id = ?', whereArgs: [id]);
  }

  /// Stable random token for this installation; never display it as a username.
  Future<String> getOrCreateAuthorToken() async {
    final rows = await _database.query('app_meta', columns: ['value'], where: 'key = ?', whereArgs: ['author_token'], limit: 1);
    if (rows.isNotEmpty) return rows.first['value']! as String;
    final random = Random.secure();
    final bytes = List<int>.generate(24, (_) => random.nextInt(256));
    final token = convert.base64UrlEncode(bytes).replaceAll('=', '');
    await _database.insert('app_meta', {'key': 'author_token', 'value': token}, conflictAlgorithm: ConflictAlgorithm.ignore);
    final saved = await _database.query('app_meta', columns: ['value'], where: 'key = ?', whereArgs: ['author_token'], limit: 1);
    return saved.first['value']! as String;
  }

  Future<void> close() => _database.close();
}
