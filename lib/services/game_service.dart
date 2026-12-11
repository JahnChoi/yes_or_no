import 'package:cloud_firestore/cloud_firestore.dart';

import '../models.dart';
import 'game_history.dart';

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

  /// Admin setting: when true, each new round waits for the admin to begin it.
  Stream<bool> beginEachRound() =>
      _meta.snapshots().map((s) => s.data()?['beginEachRound'] == true);

  Future<bool> _beginEachRoundNow() async =>
      (await _meta.get()).data()?['beginEachRound'] == true;

  Stream<Game?> game(String gameId) =>
      _games.doc(gameId).snapshots().map((s) => s.exists ? Game.fromDoc(s) : null);

  Stream<List<Player>> players(String gameId) => _players(gameId)
      .snapshots()
      .map((q) => q.docs.map(Player.fromDoc).toList(growable: false));

  // ---- Player actions -------------------------------------------------------

  /// Adds the player to the game if they are not in it yet, recording the
  /// round they joined in (earlier rounds don't count as unanswered).
  Future<void> ensureJoined(String gameId, String uid, String name) {
    final ref = _players(gameId).doc(uid);
    return _db.runTransaction((tx) async {
      if ((await tx.get(ref)).exists) return;
      final game = await tx.get(_games.doc(gameId));
      tx.set(ref, {
        'name': name,
        'answers': <String, String>{},
        'times': <String, int>{},
        'changes': <String, int>{},
        'joinedAt': FieldValue.serverTimestamp(),
        'joinedRound': (game.data()?['round'] as num?)?.toInt() ?? 1,
      });
    });
  }

  /// Records (or changes) the player's pick for [round] with the stopwatch
  /// time since the round began on their screen, and how many times they have
  /// switched their pick this round. Rejected by the security rules before
  /// the round begins and once the admin has revealed it.
  Future<void> submitAnswer(
    String gameId,
    String uid,
    int round,
    Answer answer, {
    required int elapsedMs,
    required int changes,
  }) =>
      _players(gameId).doc(uid).update({
        'answers.$round': answer.name,
        'times.$round': elapsedMs,
        'changes.$round': changes,
      });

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

  /// Called when an admin signs out: if the current game is over (or gone),
  /// clears the current-game pointer so every player drops back to "Waiting
  /// for the admin to start a game" instead of staring at the old
  /// leaderboard. A game still in progress is left alone. Done in a
  /// transaction so a game another admin has just started is never cleared.
  Future<void> closeEndedGame() => _db.runTransaction((tx) async {
        final meta = await tx.get(_meta);
        final gameId = meta.data()?['currentGameId'] as String?;
        if (gameId == null) return;
        final game = await tx.get(_games.doc(gameId));
        if (game.exists && game.data()?['status'] == 'active') return;
        tx.update(_meta, {'currentGameId': null});
      });

  Future<void> setBeginEachRound(bool value) =>
      _meta.set({'beginEachRound': value}, SetOptions(merge: true));

  Future<void> startGame() async {
    final ref = _games.doc();
    final batch = _db.batch()
      ..set(ref, {
        'round': 1,
        'status': 'active',
        'results': <String, String>{},
        'roundStarted': !await _beginEachRoundNow(),
        'startedAt': FieldValue.serverTimestamp(),
      })
      ..set(_meta, {'currentGameId': ref.id}, SetOptions(merge: true));
    await batch.commit();
  }

  /// Opens [round] for answers when rounds are begun manually.
  Future<void> beginRound(String gameId, int round) {
    final ref = _games.doc(gameId);
    return _db.runTransaction((tx) async {
      final data = (await tx.get(ref)).data();
      if (data?['round'] != round || data?['status'] != 'active') return;
      if (data?['roundStarted'] != false) return;
      tx.update(ref, {'roundStarted': true});
    });
  }

  /// Sets the correct answer for [round] and moves the game to the next round.
  /// The next round waits for [beginRound] if the begin-each-round setting is
  /// on at this moment, which is why toggling it takes effect next round.
  /// A transaction guards against double clicks resolving two rounds at once.
  Future<void> revealAnswer(String gameId, int round, Answer answer) {
    final ref = _games.doc(gameId);
    return _db.runTransaction((tx) async {
      final snap = await tx.get(ref);
      final meta = await tx.get(_meta);
      final current = (snap.data()?['round'] as num?)?.toInt();
      if (current != round || snap.data()?['status'] != 'active') return;
      if (snap.data()?['roundStarted'] == false) return;
      tx.update(ref, {
        'results.$round': answer.name,
        'round': round + 1,
        'roundStarted': meta.data()?['beginEachRound'] != true,
      });
    });
  }

  /// Ends the game, then saves its results to the history. The game ends even
  /// if saving fails (that throws [ResultsNotSaved]).
  Future<void> endGame(String gameId) async {
    await _games.doc(gameId).update({
      'status': 'ended',
      'endedAt': FieldValue.serverTimestamp(),
    });
    try {
      await saveGameResults(gameId);
    } catch (e) {
      throw ResultsNotSaved(e);
    }
  }

  /// Writes the game's `gameResults` record and a `playerResults` record for
  /// each player in it (see game_history.dart), scored as on the final
  /// leaderboard. Safe to run again: it overwrites the same documents.
  Future<void> saveGameResults(String gameId) async {
    final snap = await _games.doc(gameId).get();
    if (!snap.exists) return;
    final game = Game.fromDoc(snap);
    final players = (await _players(gameId).get()).docs.map(Player.fromDoc).toList();
    final standings = standingsFor(game, players);
    final startedAt = snap.data()?['startedAt'];
    final endedAt = snap.data()?['endedAt'];
    final savedAt = FieldValue.serverTimestamp();

    final writes = <(DocumentReference<Map<String, dynamic>>, Map<String, dynamic>)>[
      (
        _db.collection('gameResults').doc(gameId),
        {
          ...gameRecord(game, standings, startedAt: startedAt, endedAt: endedAt),
          'savedAt': savedAt,
        },
      ),
      for (final s in standings)
        (
          _db.collection('playerResults').doc('${gameId}_${s.player.uid}'),
          {
            ...playerRecord(game, s, standings, startedAt: startedAt, endedAt: endedAt),
            'savedAt': savedAt,
          },
        ),
    ];
    // A batch holds at most 500 writes.
    for (var i = 0; i < writes.length; i += 450) {
      final batch = _db.batch();
      for (final (ref, data) in writes.skip(i).take(450)) {
        batch.set(ref, data);
      }
      await batch.commit();
    }
  }
}
