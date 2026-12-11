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

Map<int, Answer> _parseAnswers(Object? raw) {
  final out = <int, Answer>{};
  if (raw is Map) {
    raw.forEach((key, value) {
      final round = int.tryParse('$key');
      final answer = Answer.parse(value);
      if (round != null && answer != null) out[round] = answer;
    });
  }
  return out;
}

class Game {
  const Game({
    required this.id,
    required this.round,
    required this.isActive,
    required this.results,
  });

  final String id;

  /// The round currently being played (1-based). Rounds before it are resolved.
  final int round;
  final bool isActive;

  /// The admin's correct answer for every resolved round.
  final Map<int, Answer> results;

  int get roundsPlayed => results.length;

  factory Game.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const {};
    return Game(
      id: doc.id,
      round: (data['round'] as num?)?.toInt() ?? 1,
      isActive: data['status'] == 'active',
      results: _parseAnswers(data['results']),
    );
  }
}

class Player {
  const Player({required this.uid, required this.name, required this.answers});

  final String uid;
  final String name;
  final Map<int, Answer> answers;

  int scoreIn(Game game) {
    var score = 0;
    game.results.forEach((round, correct) {
      if (answers[round] == correct) score++;
    });
    return score;
  }

  factory Player.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const {};
    return Player(
      uid: doc.id,
      name: (data['name'] as String?) ?? 'Player',
      answers: _parseAnswers(data['answers']),
    );
  }
}

class Standing {
  const Standing({required this.player, required this.score, required this.rank});

  final Player player;
  final int score;
  final int rank;
}

/// Players sorted by score (desc) then name, with tied scores sharing a rank.
List<Standing> standingsFor(Game game, List<Player> players) {
  final scored = [
    for (final p in players) (player: p, score: p.scoreIn(game)),
  ]..sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      return byScore != 0
          ? byScore
          : a.player.name.toLowerCase().compareTo(b.player.name.toLowerCase());
    });

  final standings = <Standing>[];
  for (var i = 0; i < scored.length; i++) {
    final rank = i > 0 && scored[i].score == scored[i - 1].score
        ? standings[i - 1].rank
        : i + 1;
    standings.add(Standing(player: scored[i].player, score: scored[i].score, rank: rank));
  }
  return standings;
}
