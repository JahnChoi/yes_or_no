import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yes_or_no/models.dart';
import 'package:yes_or_no/screens/game_screen.dart';
import 'package:yes_or_no/screens/leaderboard_screen.dart';
import 'package:yes_or_no/screens/name_entry_screen.dart';
import 'package:yes_or_no/services/sounds/sounds.dart';
import 'package:yes_or_no/theme.dart';
import 'package:yes_or_no/widgets/confetti_rain.dart';

Widget _wrap(Widget child) => MaterialApp(
      theme: buildDarkTheme(),
      scaffoldMessengerKey: scaffoldMessengerKey,
      home: child,
    );

void _desktop(WidgetTester tester) {
  tester.view.physicalSize = const Size(1400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

GameScreen _gameScreen({
  required Game game,
  required List<Player> players,
  String myUid = 'me',
  bool isAdmin = false,
  Future<void> Function(Answer, AnswerTiming?)? onAnswer,
  Future<void> Function()? onBeginRound,
  Key? key,
}) =>
    GameScreen(
      key: key,
      game: game,
      players: players,
      myUid: myUid,
      isAdmin: isAdmin,
      onAnswer: onAnswer ?? (_, _) async {},
      onEndGame: () async {},
      onAdminLogin: () {},
      onSignOut: () {},
      onBeginRound: onBeginRound,
      onBeginEachRoundChanged: isAdmin ? (_) {} : null,
    );

void main() {
  testWidgets('name entry requires a name before joining', (tester) async {
    String? joined;
    await tester.pumpWidget(_wrap(NameEntryScreen(
      onJoin: (name) async => joined = name,
      onAdminLogin: () {},
    )));

    expect(find.text('Admin Login'), findsOneWidget);
    await tester.tap(find.text('Join Game'));
    await tester.pump();
    expect(find.text('Please enter your name'), findsOneWidget);
    expect(joined, isNull);

    await tester.enterText(find.byType(TextField), '  Sam ');
    await tester.tap(find.text('Join Game'));
    await tester.pump();
    expect(joined, 'Sam');
  });

  testWidgets('player sees round, YES/NO buttons and scores; no admin controls', (tester) async {
    _desktop(tester);
    await tester.pumpWidget(_wrap(_gameScreen(
      game: const Game(id: 'g', round: 3, isActive: true, results: {1: Answer.yes, 2: Answer.no}),
      players: const [
        Player(uid: 'me', name: 'Sam', answers: {1: Answer.yes, 2: Answer.no}),
        Player(uid: 'b', name: 'Alex', answers: {1: Answer.no}),
      ],
    )));

    expect(find.text('Round 3'), findsOneWidget);
    expect(find.text('YES'), findsOneWidget);
    expect(find.text('NO'), findsOneWidget);
    expect(find.text('End Game'), findsNothing);
    expect(find.text('ADMIN'), findsNothing);
    expect(find.text('Begin each round'), findsNothing);
    expect(find.text('Sam (you)'), findsOneWidget);
  });

  testWidgets('answers carry stopwatch time and a change counter; same pick is ignored',
      (tester) async {
    _desktop(tester);
    const game = Game(id: 'g', round: 1, isActive: true, results: {});
    final sent = <(Answer, AnswerTiming?)>[];
    var me = const Player(uid: 'me', name: 'Sam', answers: {});

    Future<void> pump() => tester.pumpWidget(_wrap(_gameScreen(
          key: const ValueKey('screen'),
          game: game,
          players: [me],
          onAnswer: (a, t) async {
            sent.add((a, t));
            // Mirror what Firestore would hand back for the player's own doc.
            me = Player(
              uid: 'me',
              name: 'Sam',
              answers: {1: a},
              times: {1: t!.elapsedMs},
              changes: {1: t.changes},
            );
          },
        )));

    await pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
    await tester.tap(find.text('YES'));
    await pump();
    expect(sent.single.$1, Answer.yes);
    expect(sent.single.$2!.changes, 0);
    final firstMs = sent.single.$2!.elapsedMs;
    expect(firstMs, greaterThanOrEqualTo(40));

    await tester.tap(find.text('YES')); // same pick: nothing sent
    await pump();
    expect(sent, hasLength(1));

    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
    await tester.tap(find.text('NO'));
    await pump();
    await tester.tap(find.text('YES'));
    await pump();
    expect([for (final s in sent) s.$2!.changes], [0, 1, 2]);
    // The latest answer's time is measured from the round start, not the last tap.
    expect(sent.last.$2!.elapsedMs, greaterThanOrEqualTo(firstMs + 40));
  });

  testWidgets('waiting round: players wait, admin gets Begin Round, YES/NO locked',
      (tester) async {
    _desktop(tester);
    const waiting = Game(
        id: 'g', round: 2, isActive: true, results: {1: Answer.yes}, roundStarted: false);
    const players = [Player(uid: 'me', name: 'Sam', answers: {})];
    var answers = 0, begins = 0;

    await tester.pumpWidget(_wrap(_gameScreen(
      key: const ValueKey('player'),
      game: waiting,
      players: players,
      onAnswer: (_, _) async => answers++,
    )));
    expect(find.text('Waiting for the admin to begin round 2…'), findsOneWidget);
    await tester.tap(find.text('YES'), warnIfMissed: false);
    await tester.pump();
    expect(answers, 0);

    // Once begun, the player can answer.
    await tester.pumpWidget(_wrap(_gameScreen(
      key: const ValueKey('player'),
      game: const Game(id: 'g', round: 2, isActive: true, results: {1: Answer.yes}),
      players: players,
      onAnswer: (_, _) async => answers++,
    )));
    expect(find.textContaining('Waiting for the admin'), findsNothing);
    await tester.tap(find.text('YES'));
    await tester.pump();
    expect(answers, 1);

    await tester.pumpWidget(_wrap(_gameScreen(
      key: const ValueKey('admin'),
      game: waiting,
      players: players,
      myUid: 'admin',
      isAdmin: true,
      onAnswer: (_, _) async => answers++,
      onBeginRound: () async => begins++,
    )));
    expect(find.text('Begin each round'), findsOneWidget);
    expect(find.text('Waiting to begin'), findsOneWidget);
    await tester.tap(find.text('YES'), warnIfMissed: false);
    await tester.pump();
    expect(answers, 1);
    await tester.tap(find.text('Begin Round 2'));
    await tester.pump();
    expect(begins, 1);
  });

  testWidgets('admin can remove a player after confirming; players cannot', (tester) async {
    _desktop(tester);
    const game = Game(id: 'g', round: 1, isActive: true, results: {});
    const players = [
      Player(uid: 'a', name: 'Alex', answers: {}),
      Player(uid: 'b', name: 'Bo', answers: {}),
    ];
    Player? removed;

    Widget screen({required bool admin}) => _wrap(GameScreen(
          key: ValueKey(admin),
          game: game,
          players: players,
          myUid: admin ? 'admin' : 'b',
          isAdmin: admin,
          onAnswer: (_, _) async {},
          onEndGame: () async {},
          onAdminLogin: () {},
          onSignOut: () {},
          onRemovePlayer: admin ? (p) async => removed = p : null,
        ));

    await tester.pumpWidget(screen(admin: false));
    expect(find.byTooltip('Remove Alex'), findsNothing);

    await tester.pumpWidget(screen(admin: true));
    await tester.tap(find.byTooltip('Remove Alex'));
    await tester.pumpAndSettle();
    expect(find.text('Remove Alex?'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(removed, isNull);

    await tester.tap(find.byTooltip('Remove Alex'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
    await tester.pumpAndSettle();
    expect(removed?.uid, 'a');
  });

  group('standings', () {
    const game = Game(
      id: 'g',
      round: 4,
      isActive: false,
      results: {1: Answer.yes, 2: Answer.no, 3: Answer.yes},
    );

    test('rank by correct answers, ties broken by faster average time', () {
      final s = standingsFor(game, const [
        Player(uid: 'slow', name: 'Slow', answers: {1: Answer.yes, 2: Answer.no},
            times: {1: 3000, 2: 3000}),
        Player(uid: 'fast', name: 'Fast', answers: {1: Answer.yes, 2: Answer.no},
            times: {1: 1000, 2: 1200}),
        Player(uid: 'best', name: 'Best',
            answers: {1: Answer.yes, 2: Answer.no, 3: Answer.yes}, times: {1: 5000, 2: 5000, 3: 5000}),
        Player(uid: 'twin', name: 'Twin', answers: {1: Answer.yes, 2: Answer.no},
            times: {1: 1100, 2: 1100}),
      ]);
      expect([for (final x in s) x.player.name], ['Best', 'Fast', 'Twin', 'Slow']);
      // Fast and Twin both average 1.100 s with 2 correct: they share a rank.
      expect([for (final x in s) x.rank], [1, 2, 2, 4]);
      expect(s[2].avgMs, 1100);
    });

    test('unanswered counts only rounds since joining; changes add up', () {
      final s = standingsFor(game, const [
        Player(uid: 'late', name: 'Late', joinedRound: 3, answers: {3: Answer.no},
            times: {3: 900}, changes: {3: 2}),
        Player(uid: 'idle', name: 'Idle', answers: {2: Answer.no}, times: {2: 400},
            changes: {2: 1}),
      ]);
      final late = s.firstWhere((x) => x.player.uid == 'late');
      final idle = s.firstWhere((x) => x.player.uid == 'idle');
      expect(late.unanswered, 0);
      expect([for (final r in late.rounds) r.round], [3]);
      expect(late.totalChanges, 2);
      expect(idle.unanswered, 2);
      expect(idle.score, 1);
      expect(idle.avgMs, 400);
    });

    test('formatSeconds shows milliseconds', () {
      expect(formatSeconds(1203), '1.203 s');
      expect(formatSeconds(45), '0.045 s');
    });
  });

  testWidgets('leaderboard shows unanswered, avg time and per-round detail', (tester) async {
    _desktop(tester);
    await tester.pumpWidget(_wrap(LeaderboardScreen(
      game: const Game(id: 'g', round: 4, isActive: false,
          results: {1: Answer.yes, 2: Answer.no, 3: Answer.yes}),
      players: const [
        Player(uid: 'a', name: 'Sam', answers: {1: Answer.yes, 2: Answer.yes},
            times: {1: 1203, 2: 2010}, changes: {2: 2}),
      ],
      myUid: 'x',
      isAdmin: false,
      onNewGame: () async {},
      onSignOut: () {},
    )));

    expect(find.text('Total rounds played: 3'), findsOneWidget);
    expect(find.text('Avg 1.607 s  ·  1 unanswered  ·  2 answer changes'), findsOneWidget);
    expect(find.text('1 / 3'), findsOneWidget);
    expect(find.text('R2'), findsNothing);

    await tester.tap(find.text('Sam'));
    await tester.pumpAndSettle();
    expect(find.text('R1'), findsOneWidget);
    expect(find.text('1.203 s'), findsOneWidget);
    expect(find.text('2.010 s'), findsOneWidget);
    expect(find.text('2 answer changes'), findsOneWidget);
    expect(find.text('— unanswered'), findsOneWidget);
  });

  group('winner celebration', () {
    const ended = Game(id: 'g', round: 3, isActive: false, results: {1: Answer.yes, 2: Answer.no});
    const players = [
      Player(uid: 'win', name: 'Sam', answers: {1: Answer.yes, 2: Answer.no}, times: {1: 900, 2: 900}),
      Player(uid: 'lose', name: 'Alex', answers: {1: Answer.no, 2: Answer.no}, times: {1: 500, 2: 500}),
    ];

    Widget board({
      required String me,
      bool admin = false,
      List<Player> list = players,
      Game game = ended,
      List<ResultSound>? heard,
    }) =>
        _wrap(LeaderboardScreen(
          key: const ValueKey('board'),
          game: game,
          players: list,
          myUid: me,
          isAdmin: admin,
          onNewGame: () async {},
          onSignOut: () {},
          onResultSound: heard?.add,
        ));

    testWidgets('winner gets confetti and congratulations; it rains then stops', (tester) async {
      _desktop(tester);
      await tester.pumpWidget(board(me: 'win'));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Congratulations, Sam!'), findsOneWidget);
      expect(find.text('You won the game with 2 of 2 correct.'), findsOneWidget);
      expect(find.byType(ConfettiRain), findsOneWidget);
      // The shower ends on its own and the leaderboard stays usable.
      await tester.pumpAndSettle();
      expect(find.text('Congratulations, Sam!'), findsOneWidget);
    });

    testWidgets('other players and the admin get no celebration', (tester) async {
      _desktop(tester);
      await tester.pumpWidget(board(me: 'lose'));
      expect(find.textContaining('Congratulations'), findsNothing);
      expect(find.byType(ConfettiRain), findsNothing);

      await tester.pumpWidget(board(me: 'admin', admin: true));
      expect(find.textContaining('Congratulations'), findsNothing);
      expect(find.byType(ConfettiRain), findsNothing);
    });

    testWidgets('a tie for first says so', (tester) async {
      _desktop(tester);
      await tester.pumpWidget(board(me: 'win', list: const [
        Player(uid: 'win', name: 'Sam', answers: {1: Answer.yes}, times: {1: 800}),
        Player(uid: 'b', name: 'Bo', answers: {1: Answer.yes}, times: {1: 800}),
      ]));
      await tester.pumpAndSettle();
      expect(find.text('You tied for first with 1 of 2 correct.'), findsOneWidget);
    });

    testWidgets('celebrates when the player list arrives after the board opens', (tester) async {
      _desktop(tester);
      await tester.pumpWidget(board(me: 'win', list: const []));
      expect(find.byType(ConfettiRain), findsNothing);
      await tester.pumpWidget(board(me: 'win'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(ConfettiRain), findsOneWidget);
      expect(find.text('Congratulations, Sam!'), findsOneWidget);
      await tester.pumpAndSettle();
    });

    testWidgets('no confetti when the device asks for reduced motion', (tester) async {
      _desktop(tester);
      await tester.pumpWidget(MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: board(me: 'win'),
      ));
      expect(find.text('Congratulations, Sam!'), findsOneWidget);
      expect(find.byType(ConfettiRain), findsNothing);
    });

    testWidgets('a nobody-scored game has no winner', (tester) async {
      _desktop(tester);
      await tester.pumpWidget(board(me: 'win', list: const [
        Player(uid: 'win', name: 'Sam', answers: {1: Answer.no}),
      ]));
      expect(find.textContaining('Congratulations'), findsNothing);
    });

    testWidgets('winner hears the victory sound, others the defeat sound, once', (tester) async {
      _desktop(tester);
      final won = <ResultSound>[], lost = <ResultSound>[];
      await tester.pumpWidget(board(me: 'win', heard: won));
      await tester.pumpWidget(board(me: 'win', heard: won)); // a rebuild doesn't replay
      await tester.pumpAndSettle();
      expect(won, [ResultSound.victory]);

      await tester.pumpWidget(Container());
      await tester.pumpWidget(board(me: 'lose', heard: lost));
      await tester.pumpAndSettle();
      expect(lost, [ResultSound.defeat]);
    });

    testWidgets('sound waits for the player list, then plays once', (tester) async {
      _desktop(tester);
      final heard = <ResultSound>[];
      await tester.pumpWidget(board(me: 'lose', list: const [], heard: heard));
      expect(heard, isEmpty);
      await tester.pumpWidget(board(me: 'lose', heard: heard));
      await tester.pumpWidget(board(me: 'lose', heard: heard));
      expect(heard, [ResultSound.defeat]);
    });

    testWidgets('no sound for the admin, a removed player, or a game with no rounds',
        (tester) async {
      _desktop(tester);
      final heard = <ResultSound>[];
      await tester.pumpWidget(board(me: 'admin', admin: true, heard: heard));
      await tester.pumpWidget(Container());
      await tester.pumpWidget(board(me: 'gone', heard: heard));
      await tester.pumpWidget(Container());
      await tester.pumpWidget(board(
        me: 'win',
        heard: heard,
        game: const Game(id: 'g', round: 1, isActive: false, results: {}),
      ));
      expect(heard, isEmpty);
    });
  });
}
