import 'package:cloud_firestore/cloud_firestore.dart';

import '../models.dart';

class GameService {
  GameService({FirebaseFirestore? db}) : _db = db ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  DocumentReference<Map<String, dynamic>> get _meta => _db.collection('meta').doc('state');
  CollectionReference<Map<String, dynamic>> get _games => _db.collection('games');
  CollectionReference<Map<String, dynamic>> _players(String gameId) =>
      _games.doc(gameId).collection('players');

  /// The id of the current (or most recently ended) game, or null if none yet.
  Stream<String?> currentGameId() =>
      _meta.snapshots().map((s) => s.data()?['currentGameId'] as String?);

  Stream<Game?> game(String gameId) =>
      _games.doc(gameId).snapshots().map((s) => s.exists ? Game.fromDoc(s) : null);

  Stream<List<Player>> players(String gameId) => _players(gameId)
      .snapshots()
      .map((q) => q.docs.map(Player.fromDoc).toList(growable: false));

  // ---- Player actions -------------------------------------------------------

  /// Adds the player to the game if they are not in it yet.
  Future<void> ensureJoined(String gameId, String uid, String name) async {
    final ref = _players(gameId).doc(uid);
    final snap = await ref.get();
    if (!snap.exists) {
      await ref.set({
        'name': name,
        'answers': <String, String>{},
        'joinedAt': FieldValue.serverTimestamp(),
      });
    }
  }

  /// Records (or changes) the player's pick for [round]. Rejected by the
  /// security rules once the admin has revealed that round.
  Future<void> submitAnswer(String gameId, String uid, int round, Answer answer) =>
      _players(gameId).doc(uid).update({'answers.$round': answer.name});

  /// Removes the player from the game, so they drop off the scoreboard and the
  /// final leaderboard.
  Future<void> leaveGame(String gameId, String uid) => _players(gameId).doc(uid).delete();

  // ---- Admin actions --------------------------------------------------------

  /// Removes a player from the game and deletes their saved name, which also
  /// sends them back to name entry if their tab is still open.
  Future<void> removePlayer(String gameId, String uid) => (_db.batch()
        ..delete(_players(gameId).doc(uid))
        ..delete(_db.collection('users').doc(uid)))
      .commit();

  /// Removes [uid] from whichever game is current, if there is one.
  Future<void> removeFromCurrentGame(String uid) async {
    final gameId = (await _meta.get()).data()?['currentGameId'] as String?;
    if (gameId != null) await removePlayer(gameId, uid);
  }

  Future<void> startGame() async {
    final ref = _games.doc();
    final batch = _db.batch()
      ..set(ref, {
        'round': 1,
        'status': 'active',
        'results': <String, String>{},
        'startedAt': FieldValue.serverTimestamp(),
      })
      ..set(_meta, {'currentGameId': ref.id});
    await batch.commit();
  }

  /// Sets the correct answer for [round] and moves the game to the next round.
  /// A transaction guards against double clicks resolving two rounds at once.
  Future<void> revealAnswer(String gameId, int round, Answer answer) {
    final ref = _games.doc(gameId);
    return _db.runTransaction((tx) async {
      final snap = await tx.get(ref);
      final current = (snap.data()?['round'] as num?)?.toInt();
      if (current != round || snap.data()?['status'] != 'active') return;
      tx.update(ref, {'results.$round': answer.name, 'round': round + 1});
    });
  }

  Future<void> endGame(String gameId) => _games.doc(gameId).update({
        'status': 'ended',
        'endedAt': FieldValue.serverTimestamp(),
      });
}
