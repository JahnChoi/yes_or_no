import 'package:flutter_test/flutter_test.dart';
import 'package:yes_or_no/models.dart';
import 'package:yes_or_no/services/game_history.dart';

void main() {
  // Answers: 1 YES, 2 NO, 3 YES.
  const game = Game(
    id: 'g1',
    round: 4,
    isActive: false,
    results: {1: Answer.yes, 2: Answer.no, 3: Answer.yes},
  );
  const ann = Player(
    uid: 'a',
    name: 'Ann',
    answers: {1: Answer.yes, 2: Answer.no, 3: Answer.no},
    times: {1: 1000, 2: 2000, 3: 3000},
    changes: {2: 1},
  );
  const bo = Player(
    uid: 'b',
    name: 'Bo',
    answers: {1: Answer.yes, 2: Answer.no, 3: Answer.yes},
    times: {1: 4000, 2: 4000, 3: 4000},
  );
  // Joined in round 3 and never answered.
  const cy = Player(uid: 'c', name: 'Cy', answers: {}, joinedRound: 3);
  // Answered round 1 only (wrong), then went quiet.
  const dee = Player(uid: 'd', name: '  Dee   DEE ', answers: {1: Answer.no}, times: {1: 500});

  final standings = standingsFor(game, const [ann, bo, cy, dee]);
  Map<String, dynamic> recordOf(String uid) =>
      playerRecord(game, standings.firstWhere((s) => s.player.uid == uid), standings,
          startedAt: 'start', endedAt: 'end');

  test('late joiner is scored only on rounds since joining; missed ones still count', () {
    final cyStanding = standings.firstWhere((s) => s.player.uid == 'c');
    expect(cyStanding.rounds.map((r) => r.round), [3]);
    expect(cyStanding.unanswered, 1);
    final bo = standings.firstWhere((s) => s.player.uid == 'b');
    expect(bo.rounds.length, 3);
  });

  test('game record: answers, winners and standings in leaderboard order', () {
    final r = gameRecord(game, standings, startedAt: 'start', endedAt: 'end');
    expect(r['gameId'], 'g1');
    expect(r['startedAt'], 'start');
    expect(r['endedAt'], 'end');
    expect(r['rounds'], 3);
    expect(r['results'], {'1': 'yes', '2': 'no', '3': 'yes'});
    expect(r['playerCount'], 4);
    expect(r['winners'], [
      {'uid': 'b', 'name': 'Bo'},
    ]);
    final rows = (r['standings'] as List).cast<Map<String, dynamic>>();
    // Bo 3 right; Ann 2; Dee and Cy 0 each, Dee first on time (Cy has none).
    expect(rows.map((s) => s['uid']), ['b', 'a', 'd', 'c']);
    expect(rows.map((s) => s['rank']), [1, 2, 3, 4]);
    expect(rows.first, {
      'uid': 'b',
      'name': 'Bo',
      'rank': 1,
      'correct': 3,
      'unanswered': 0,
      'avgMs': 4000,
    });
    expect(rows.last['avgMs'], isNull);
  });

  test('player record: totals, timing and every pick', () {
    expect(recordOf('a'), {
      'gameId': 'g1',
      'uid': 'a',
      'name': 'Ann',
      'nameKey': 'ann',
      'startedAt': 'start',
      'endedAt': 'end',
      'rank': 2,
      'playerCount': 4,
      'won': false,
      'sharedWin': false,
      'gameRounds': 3,
      'rounds': 3,
      'joinedRound': 1,
      'correct': 2,
      'wrong': 1,
      'unanswered': 0,
      'totalMs': 6000,
      'timedRounds': 3,
      'avgMs': 2000,
      'changes': 1,
      'answers': {'1': 'yes', '2': 'no', '3': 'no'},
      'times': {'1': 1000, '2': 2000, '3': 3000},
      'roundChanges': {'1': 0, '2': 1, '3': 0},
    });
    final bo = recordOf('b');
    expect(bo['won'], isTrue);
    expect(bo['sharedWin'], isFalse);
    expect(bo['correct'], 3);
  });

  test('player record: a late joiner counts only rounds since joining', () {
    final r = recordOf('c');
    expect(r['gameRounds'], 3);
    expect(r['rounds'], 1);
    expect(r['joinedRound'], 3);
    expect(r['unanswered'], 1);
    expect(r['correct'], 0);
    expect(r['wrong'], 0);
    expect(r['totalMs'], 0);
    expect(r['timedRounds'], 0);
    expect(r['avgMs'], isNull);
    expect(r['answers'], isEmpty);
    expect(r['times'], isEmpty);
    expect(r['won'], isFalse);
  });

  test('player record: unanswered rounds and a messy name', () {
    final r = recordOf('d');
    expect(r['name'], '  Dee   DEE ');
    expect(r['nameKey'], 'dee dee');
    expect(r['rounds'], 3);
    expect(r['correct'], 0);
    expect(r['wrong'], 1);
    expect(r['unanswered'], 2);
    expect(r['answers'], {'1': 'no'});
    expect(r['times'], {'1': 500});
  });

  test('a tie for first: every winner is listed and marked as a shared win', () {
    const twin = Player(
      uid: 't',
      name: 'Twin',
      answers: {1: Answer.yes, 2: Answer.no, 3: Answer.yes},
      times: {1: 4000, 2: 4000, 3: 4000},
    );
    final tied = standingsFor(game, const [ann, bo, twin]);
    final r = gameRecord(game, tied);
    expect((r['winners'] as List).map((w) => (w as Map)['uid']), ['b', 't']);
    for (final s in tied.where((s) => s.rank == 1)) {
      final p = playerRecord(game, s, tied);
      expect(p['won'], isTrue);
      expect(p['sharedWin'], isTrue);
      expect(p['rank'], 1);
    }
    expect(playerRecord(game, tied.firstWhere((s) => s.player.uid == 'a'), tied)['won'], isFalse);
  });

  test('nobody wins a game where no one got anything right', () {
    const wrong = Player(uid: 'w', name: 'Wrong', answers: {1: Answer.no, 2: Answer.yes});
    final s = standingsFor(game, const [wrong]);
    expect(gameRecord(game, s)['winners'], isEmpty);
    expect(playerRecord(game, s.single, s)['won'], isFalse);
    expect(playerRecord(game, s.single, s)['rank'], 1);
  });

  test('records hold only values Firestore can store', () {
    void check(Object? v, String path) {
      if (v == null || v is String || v is int || v is bool) return;
      if (v is List) {
        for (var i = 0; i < v.length; i++) {
          check(v[i], '$path[$i]');
        }
        return;
      }
      if (v is Map) {
        v.forEach((k, value) {
          expect(k, isA<String>(), reason: '$path key');
          check(value, '$path.$k');
        });
        return;
      }
      fail('$path is a ${v.runtimeType}');
    }

    check(gameRecord(game, standings), 'game');
    for (final s in standings) {
      check(playerRecord(game, s, standings), s.player.uid);
    }
  });

  test('saving fails politely: the message says the game did end', () {
    expect(
      ResultsNotSaved('permission-denied').toString(),
      'The game ended, but its results could not be saved: permission-denied',
    );
  });
}
