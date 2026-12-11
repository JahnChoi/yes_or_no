import 'package:cloud_firestore/cloud_firestore.dart';

enum Answer {
  yes,
  no;

  static Answer? parse(Object? value) => switch (value) {
        'yes' => Answer.yes,
        'no' => Answer.no,
        _ => null,
      };

  String get label => name.toUpperCase();
}

/// Reads a `{ "<round>": value }` map, keeping entries [parse] accepts.
Map<int, T> _parseRoundMap<T>(Object? raw, T? Function(Object? value) parse) {
  final out = <int, T>{};
  if (raw is Map) {
    raw.forEach((key, value) {
      final round = int.tryParse('$key');
      final parsed = parse(value);
      if (round != null && parsed != null) out[round] = parsed;
    });
  }
  return out;
}

int? _parseInt(Object? value) => value is num ? value.toInt() : null;

/// `1234` ms → `1.234 s`.
String formatSeconds(num ms) => '${(ms / 1000).toStringAsFixed(3)} s';

class Game {
  const Game({
    required this.id,
    required this.round,
    required this.isActive,
    required this.results,
    this.roundStarted = true,
  });

  final String id;

  /// The round currently being played (1-based). Rounds before it are resolved.
  final int round;
  final bool isActive;

  /// The admin's correct answer for every resolved round.
  final Map<int, Answer> results;

  /// False while the current round waits for the admin to begin it.
  final bool roundStarted;

  int get roundsPlayed => results.length;

  factory Game.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const {};
    return Game(
      id: doc.id,
      round: _parseInt(data['round']) ?? 1,
      isActive: data['status'] == 'active',
      results: _parseRoundMap(data['results'], Answer.parse),
      roundStarted: data['roundStarted'] != false,
    );
  }
}

class Player {
  const Player({
    required this.uid,
    required this.name,
    required this.answers,
    this.times = const {},
    this.changes = const {},
    this.joinedRound = 1,
  });

  final String uid;
  final String name;
  final Map<int, Answer> answers;

  /// Per round: ms from the round becoming clickable to the latest answer.
  final Map<int, int> times;

  /// Per round: how many times the pick was switched (0 = answered once).
  final Map<int, int> changes;

  /// The round this player joined in; earlier rounds don't count as unanswered.
  final int joinedRound;

  factory Player.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const {};
    return Player(
      uid: doc.id,
      name: (data['name'] as String?) ?? 'Player',
      answers: _parseRoundMap(data['answers'], Answer.parse),
      times: _parseRoundMap(data['times'], _parseInt),
      changes: _parseRoundMap(data['changes'], _parseInt),
      joinedRound: _parseInt(data['joinedRound']) ?? 1,
    );
  }
}

/// One resolved round from a player's point of view.
class RoundResult {
  const RoundResult({
    required this.round,
    required this.correctAnswer,
    this.answer,
    this.ms,
    this.changes = 0,
  });

  final int round;
  final Answer correctAnswer;
  final Answer? answer;
  final int? ms;
  final int changes;

  bool get answered => answer != null;
  bool get isCorrect => answer == correctAnswer;
}

class Standing {
  const Standing({
    required this.player,
    required this.rank,
    required this.score,
    required this.unanswered,
    required this.avgMs,
    required this.totalChanges,
    required this.rounds,
  });

  final Player player;
  final int rank;

  /// Correct answers.
  final int score;
  final int unanswered;

  /// Average time to answer over answered rounds; null if none.
  final double? avgMs;
  final int totalChanges;

  /// Every resolved round since the player joined, oldest first.
  final List<RoundResult> rounds;
}

Standing _statsFor(Game game, Player p) {
  final rounds = <RoundResult>[];
  var score = 0, unanswered = 0, changes = 0, timedRounds = 0, totalMs = 0;
  for (final round in game.results.keys.toList()..sort()) {
    final answer = p.answers[round];
    if (answer == null && round < p.joinedRound) continue;
    final result = RoundResult(
      round: round,
      correctAnswer: game.results[round]!,
      answer: answer,
      ms: p.times[round],
      changes: p.changes[round] ?? 0,
    );
    rounds.add(result);
    if (!result.answered) {
      unanswered++;
      continue;
    }
    if (result.isCorrect) score++;
    changes += result.changes;
    if (result.ms != null) {
      timedRounds++;
      totalMs += result.ms!;
    }
  }
  return Standing(
    player: p,
    rank: 0,
    score: score,
    unanswered: unanswered,
    avgMs: timedRounds == 0 ? null : totalMs / timedRounds,
    totalChanges: changes,
    rounds: rounds,
  );
}

int _compare(Standing a, Standing b) {
  final byScore = b.score.compareTo(a.score);
  if (byScore != 0) return byScore;
  // Tiebreak: faster average time wins; players with no timed answers go last.
  final byTime = switch ((a.avgMs, b.avgMs)) {
    (null, null) => 0,
    (null, _) => 1,
    (_, null) => -1,
    (final x?, final y?) => x.compareTo(y),
  };
  if (byTime != 0) return byTime;
  return a.player.name.toLowerCase().compareTo(b.player.name.toLowerCase());
}

/// Players ranked by correct answers, ties broken by faster average time.
/// Players equal on both share a rank.
List<Standing> standingsFor(Game game, List<Player> players) {
  final sorted = [for (final p in players) _statsFor(game, p)]..sort(_compare);
  final ranked = <Standing>[];
  for (var i = 0; i < sorted.length; i++) {
    final s = sorted[i];
    final tied = i > 0 && s.score == sorted[i - 1].score && s.avgMs == sorted[i - 1].avgMs;
    ranked.add(Standing(
      player: s.player,
      rank: tied ? ranked[i - 1].rank : i + 1,
      score: s.score,
      unanswered: s.unanswered,
      avgMs: s.avgMs,
      totalChanges: s.totalChanges,
      rounds: s.rounds,
    ));
  }
  return ranked;
}
