import '../models.dart';

// Permanent history of finished games, for a cumulative leaderboard. Written
// by the admin's app when a game ends (GameService.saveGameResults); these
// documents are never changed by play, and leaving a game doesn't delete them.
//
//   gameResults/{gameId}           one per finished game: when, the correct
//                                  answers, winners and the final standings
//   playerResults/{gameId}_{uid}   one per player per game: rank, win, correct /
//                                  wrong / unanswered, timing, answer changes
//                                  and every pick
//
// Scoring is exactly the final leaderboard's (standingsFor). A player's uid
// changes if they leave and rejoin (new anonymous sign-in), so playerResults
// also carry nameKey, the name normalized for grouping across games.

/// The game ended, but saving its results to the history failed.
class ResultsNotSaved implements Exception {
  ResultsNotSaved(this.cause);

  final Object cause;

  @override
  String toString() => 'The game ended, but its results could not be saved: $cause';
}

/// [name] trimmed, lower-cased and with runs of spaces collapsed, so " Ann "
/// and "ann" group together on a cumulative leaderboard.
String nameKey(String name) => name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

/// Won the game: first place with at least one correct answer (as on the
/// final leaderboard; ties for first all win).
bool isWinner(Standing s) => s.rank == 1 && s.score > 0;

Map<String, T> _byRound<T>(Iterable<RoundResult> rounds, T? Function(RoundResult r) value) => {
      for (final r in rounds) '${r.round}': ?value(r),
    };

/// The `gameResults/{gameId}` document (without `savedAt`). [startedAt] and
/// [endedAt] are the game document's timestamps, copied as they are.
Map<String, dynamic> gameRecord(
  Game game,
  List<Standing> standings, {
  Object? startedAt,
  Object? endedAt,
}) =>
    {
      'gameId': game.id,
      'startedAt': startedAt,
      'endedAt': endedAt,
      'rounds': game.roundsPlayed,
      'results': {for (final e in game.results.entries) '${e.key}': e.value.name},
      'playerCount': standings.length,
      'winners': [
        for (final s in standings)
          if (isWinner(s)) {'uid': s.player.uid, 'name': s.player.name},
      ],
      'standings': [
        for (final s in standings)
          {
            'uid': s.player.uid,
            'name': s.player.name,
            'rank': s.rank,
            'correct': s.score,
            'unanswered': s.unanswered,
            'avgMs': s.avgMs?.round(),
          },
      ],
    };

/// The `playerResults/{gameId}_{uid}` document for [s] (without `savedAt`).
Map<String, dynamic> playerRecord(
  Game game,
  Standing s,
  List<Standing> standings, {
  Object? startedAt,
  Object? endedAt,
}) {
  final answered = s.rounds.where((r) => r.answered).toList();
  final timed = answered.where((r) => r.ms != null);
  return {
    'gameId': game.id,
    'uid': s.player.uid,
    'name': s.player.name,
    'nameKey': nameKey(s.player.name),
    'startedAt': startedAt,
    'endedAt': endedAt,
    'rank': s.rank,
    'playerCount': standings.length,
    'won': isWinner(s),
    'sharedWin': isWinner(s) && standings.where(isWinner).length > 1,
    // Rounds the game had, and the ones that counted for this player (from
    // the round they joined in).
    'gameRounds': game.roundsPlayed,
    'rounds': s.rounds.length,
    'joinedRound': s.player.joinedRound,
    'correct': s.score,
    'wrong': answered.length - s.score,
    'unanswered': s.unanswered,
    // Sum these across games for a true overall average (totalMs / timedRounds).
    'totalMs': timed.fold<int>(0, (sum, r) => sum + r.ms!),
    'timedRounds': timed.length,
    'avgMs': s.avgMs?.round(),
    'changes': s.totalChanges,
    // Per round ('<round>' keys, like the game documents).
    'answers': _byRound(answered, (r) => r.answer!.name),
    'times': _byRound(answered, (r) => r.ms),
    'roundChanges': _byRound(answered, (r) => r.changes),
  };
}
