import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yes_or_no/models.dart';
import 'package:yes_or_no/screens/game_screen.dart';
import 'package:yes_or_no/screens/leaderboard_screen.dart';
import 'package:yes_or_no/screens/name_entry_screen.dart';
import 'package:yes_or_no/screens/waiting_screen.dart';
import 'package:yes_or_no/services/game_history.dart';
import 'package:yes_or_no/services/sounds/sounds.dart';
import 'package:yes_or_no/theme.dart';
import 'package:yes_or_no/widgets/confetti_rain.dart';
import 'package:yes_or_no/widgets/scoreboard.dart';

/// Records what would have been played.
class _FakeSounds implements SoundPlayer {
  _FakeSounds([List<GameSound>? played]) : played = played ?? [];

  final List<GameSound> played;
  final music = <String>[];
  @override
  final ValueNotifier<double> musicVolume = ValueNotifier(0.8);
  @override
  final ValueNotifier<double> effectsVolume = ValueNotifier(0.8);

  @override
  void setMusicVolume(double value) => musicVolume.value = value;

  @override
  void setEffectsVolume(double value) => effectsVolume.value = value;

  @override
  void unlock() {}

  @override
  void play(GameSound sound) => played.add(sound);

  @override
  void startMusic() => music.add('start');

  @override
  void stopMusic() => music.add('stop');
}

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
  Future<void> Function()? onEndGame,
  SoundPlayer? sounds,
  Key? key,
}) =>
    GameScreen(
      key: key,
      game: game,
      players: players,
      myUid: myUid,
      isAdmin: isAdmin,
      onAnswer: onAnswer ?? (_, _) async {},
      onEndGame: onEndGame ?? () async {},
      onAdminLogin: () {},
      onSignOut: () {},
      onBeginRound: onBeginRound,
      onBeginEachRoundChanged: isAdmin ? (_) {} : null,
      sounds: sounds,
    );

void main() {
  testWidgets('name entry requires a name before joining', (tester) async {
    String? joined;
    await tester.pumpWidget(_wrap(NameEntryScreen(
      onJoin: (name) async => joined = name,
      onAdminLogin: () {},
    )));

    expect(find.text('Admin Login'), findsOneWidget);
    expect(find.text("Welcome to Jahn's wingmen/wingwomen training.\nHelp pipe."), findsOneWidget);
    expect(find.text('Guess what the admin will pick.'), findsNothing);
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
      List<GameSound>? heard,
    }) =>
        _wrap(LeaderboardScreen(
          key: const ValueKey('board'),
          game: game,
          players: list,
          myUid: me,
          isAdmin: admin,
          onNewGame: () async {},
          onSignOut: () {},
          sounds: heard == null ? null : _FakeSounds(heard),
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
      final won = <GameSound>[], lost = <GameSound>[];
      await tester.pumpWidget(board(me: 'win', heard: won));
      await tester.pumpWidget(board(me: 'win', heard: won)); // a rebuild doesn't replay
      await tester.pumpAndSettle();
      expect(won, [GameSound.victory]);

      await tester.pumpWidget(Container());
      await tester.pumpWidget(board(me: 'lose', heard: lost));
      await tester.pumpAndSettle();
      expect(lost, [GameSound.defeat]);
    });

    testWidgets('sound waits for the player list, then plays once', (tester) async {
      _desktop(tester);
      final heard = <GameSound>[];
      await tester.pumpWidget(board(me: 'lose', list: const [], heard: heard));
      expect(heard, isEmpty);
      await tester.pumpWidget(board(me: 'lose', heard: heard));
      await tester.pumpWidget(board(me: 'lose', heard: heard));
      expect(heard, [GameSound.defeat]);
    });

    testWidgets('no sound for the admin, a removed player, or a game with no rounds',
        (tester) async {
      _desktop(tester);
      final heard = <GameSound>[];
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

  group('round sounds and answered names', () {
    const open = Game(id: 'g', round: 2, isActive: true, results: {1: Answer.yes});
    const a0 = Player(uid: 'a', name: 'Ann', answers: {});
    const b0 = Player(uid: 'b', name: 'Bo', answers: {});
    const aYes = Player(uid: 'a', name: 'Ann', answers: {2: Answer.yes}, changes: {2: 0});
    const aNo = Player(uid: 'a', name: 'Ann', answers: {2: Answer.no}, changes: {2: 1});
    const bNo = Player(uid: 'b', name: 'Bo', answers: {2: Answer.no}, changes: {2: 0});

    testWidgets('everyone hears a ding per new answer and another per answer change',
        (tester) async {
      _desktop(tester);
      final fake = _FakeSounds();
      Future<void> show(List<Player> ps, {Game game = open}) => tester.pumpWidget(_wrap(
          _gameScreen(key: const ValueKey('s'), game: game, players: ps, myUid: 'x', sounds: fake)));

      await show(const [aYes, b0]); // already answered when the screen opened: silent
      expect(fake.played, isEmpty);
      await show(const [aYes, bNo]);
      expect(fake.played, [GameSound.answered]);
      await show(const [aNo, bNo]);
      expect(fake.played, [GameSound.answered, GameSound.changed]);
      // A newcomer who arrives already answered makes no sound.
      await show(const [aNo, bNo, Player(uid: 'c', name: 'Cy', answers: {2: Answer.yes})]);
      expect(fake.played, hasLength(2));
      // The next round starting (answers reset) is silent too.
      await show(const [a0, b0], game: const Game(
          id: 'g', round: 3, isActive: true, results: {1: Answer.yes, 2: Answer.no}));
      await tester.pump(const Duration(seconds: 3));
      expect(
          fake.played.where((s) => s == GameSound.answered || s == GameSound.changed),
          hasLength(2));
    });

    testWidgets('music loops while a round is open and stops when it ends', (tester) async {
      _desktop(tester);
      final fake = _FakeSounds();
      Future<void> show(Game game) => tester.pumpWidget(_wrap(_gameScreen(
          key: const ValueKey('s'), game: game, players: const [a0], myUid: 'a', sounds: fake)));

      await show(open);
      expect(fake.music, ['start']);
      await show(open); // live updates in the same round don't restart it
      expect(fake.music, ['start']);

      // The admin reveals round 2; the next round waits for Begin.
      const waiting = Game(id: 'g', round: 3, isActive: true,
          results: {1: Answer.yes, 2: Answer.no}, roundStarted: false);
      await show(waiting);
      expect(fake.music, ['start', 'stop']);
      await tester.pump(const Duration(seconds: 3)); // result overlay goes away
      expect(fake.music, ['start', 'stop']); // still waiting: no music

      // Begin round 3: music starts again from the top.
      await show(const Game(id: 'g', round: 3, isActive: true,
          results: {1: Answer.yes, 2: Answer.no}));
      expect(fake.music, ['start', 'stop', 'start']);

      // Automatic rounds: reveal stops it, the next round restarts it.
      await show(const Game(id: 'g', round: 4, isActive: true,
          results: {1: Answer.yes, 2: Answer.no, 3: Answer.yes}));
      expect(fake.music.last, 'stop');
      await tester.pump(const Duration(seconds: 3));
      expect(fake.music, ['start', 'stop', 'start', 'stop', 'start']);

      // Leaving the game screen (game over / sign-out) stops it.
      await tester.pumpWidget(Container());
      expect(fake.music.last, 'stop');
    });

    testWidgets('at the reveal, right answers hear the cheer and wrong ones the gasp',
        (tester) async {
      _desktop(tester);
      const revealed = Game(id: 'g', round: 3, isActive: true,
          results: {1: Answer.yes, 2: Answer.no});
      const roundSounds = {GameSound.roundWin, GameSound.roundLoss};
      // Round 2's answer is NO.
      final cases = <String, (Answer?, bool, List<GameSound>)>{
        'right': (Answer.no, false, [GameSound.roundWin]),
        'wrong': (Answer.yes, false, [GameSound.roundLoss]),
        'no answer': (null, false, []),
        'admin': (null, true, []),
      };
      for (final MapEntry(key: name, value: (pick, admin, expected)) in cases.entries) {
        final fake = _FakeSounds();
        final me = Player(uid: 'a', name: 'Ann', answers: {1: Answer.yes, 2: ?pick});
        Future<void> show(Game game) => tester.pumpWidget(_wrap(_gameScreen(
            key: ValueKey(name), game: game, players: [me], myUid: 'a',
            isAdmin: admin, sounds: fake)));
        await show(open);
        await show(open); // updates within the round: no round sound
        await show(revealed);
        await tester.pump(const Duration(seconds: 3));
        expect(fake.played.where(roundSounds.contains), expected, reason: name);
        await tester.pumpWidget(Container());
      }

      // Ending the game without revealing the round: no round sound.
      final fake = _FakeSounds();
      const me = Player(uid: 'a', name: 'Ann', answers: {1: Answer.yes, 2: Answer.yes});
      await tester.pumpWidget(_wrap(_gameScreen(
          key: const ValueKey('end'), game: open, players: const [me], myUid: 'a', sounds: fake)));
      await tester.pumpWidget(_wrap(_gameScreen(
          key: const ValueKey('end'),
          game: const Game(id: 'g', round: 2, isActive: false, results: {1: Answer.yes}),
          players: const [me], myUid: 'a', sounds: fake)));
      expect(fake.played.where(roundSounds.contains), isEmpty);
      expect(fake.music.last, 'stop');
    });

    testWidgets('answered names turn green without showing the pick', (tester) async {
      _desktop(tester);
      Color? fill(String uid) => (tester
              .widget<AnimatedContainer>(find.byKey(ValueKey('name-$uid')))
              .decoration as BoxDecoration)
          .color;

      Widget board(Game game) => _wrap(Scaffold(
            body: SizedBox(
              width: 320,
              height: 400,
              child: Scoreboard(
                  game: game, players: const [aYes, b0], myUid: 'x', showAnswered: false),
            ),
          ));

      await tester.pumpWidget(board(open));
      await tester.pumpAndSettle();
      expect(fill('a'), isNot(Colors.transparent));
      expect(fill('b'), Colors.transparent);
      expect(find.text('YES'), findsNothing);
      expect(find.text('NO'), findsNothing);

      // Nothing is highlighted while a round waits to begin.
      await tester.pumpWidget(board(const Game(
          id: 'g', round: 2, isActive: true, results: {1: Answer.yes}, roundStarted: false)));
      await tester.pumpAndSettle();
      expect(fill('a'), Colors.transparent);
    });

    testWidgets('round music and sound effects have their own labeled sliders', (tester) async {
      _desktop(tester);
      final fake = _FakeSounds();
      await tester.pumpWidget(_wrap(_gameScreen(game: open, players: const [a0], sounds: fake)));
      expect(find.byIcon(Icons.volume_up_rounded), findsOneWidget);

      await tester.tap(find.byTooltip('Music and sound volume'));
      await tester.pumpAndSettle();
      expect(find.text('Round music'), findsOneWidget);
      expect(find.text('Sound effects'), findsOneWidget);
      expect(find.byType(Slider), findsNWidgets(2));
      expect(find.text('80%'), findsNWidgets(2));

      // Music all the way down: only the music goes quiet.
      await tester.drag(_slider('Round music'), const Offset(-400, 0));
      await tester.pumpAndSettle();
      expect(fake.musicVolume.value, 0);
      expect(fake.effectsVolume.value, 0.8);
      expect(find.byIcon(Icons.music_off_rounded), findsOneWidget);
      expect(find.text('Off'), findsOneWidget);
      // The effects are still on, so the top-bar speaker isn't muted.
      expect(find.byTooltip('Music and sound volume'), findsOneWidget);
      expect(find.byIcon(Icons.volume_off_rounded), findsNothing);

      // Effects down too: everything is off.
      await tester.drag(_slider('Sound effects'), const Offset(-400, 0));
      await tester.pumpAndSettle();
      expect(fake.effectsVolume.value, 0);
      expect(fake.musicVolume.value, 0);
      expect(find.byIcon(Icons.volume_off_rounded), findsNWidgets(2)); // top bar + row
      expect(find.text('Off'), findsNWidgets(2));

      // Each mute button brings back just its own sound.
      await tester.tap(find.byTooltip('Unmute sound effects'));
      await tester.pumpAndSettle();
      expect(fake.effectsVolume.value, 0.8);
      expect(fake.musicVolume.value, 0);
      await tester.tap(find.byTooltip('Unmute round music'));
      await tester.pumpAndSettle();
      expect(fake.musicVolume.value, 0.8);
    });

    testWidgets('mute buttons restore the level each slider had', (tester) async {
      _desktop(tester);
      final fake = _FakeSounds()
        ..musicVolume.value = 0.35
        ..effectsVolume.value = 0.6;
      await tester.pumpWidget(_wrap(_gameScreen(game: open, players: const [a0], sounds: fake)));
      await tester.tap(find.byTooltip('Music and sound volume'));
      await tester.pumpAndSettle();
      expect(find.text('35%'), findsOneWidget);
      expect(find.text('60%'), findsOneWidget);

      await tester.tap(find.byTooltip('Mute round music'));
      await tester.pumpAndSettle();
      expect(fake.musicVolume.value, 0);
      await tester.tap(find.byTooltip('Unmute round music'));
      await tester.pumpAndSettle();
      expect(fake.musicVolume.value, 0.35);

      await tester.tap(find.byTooltip('Mute sound effects'));
      await tester.pumpAndSettle();
      expect(fake.effectsVolume.value, 0);
      expect(fake.musicVolume.value, 0.35);
      await tester.tap(find.byTooltip('Unmute sound effects'));
      await tester.pumpAndSettle();
      expect(fake.effectsVolume.value, 0.6);
    });

    testWidgets('volume can be set while waiting for the admin to start a game', (tester) async {
      _desktop(tester);
      for (final admin in [false, true]) {
        final fake = _FakeSounds();
        await tester.pumpWidget(_wrap(WaitingScreen(
          key: ValueKey(admin),
          isAdmin: admin,
          onStart: () async {},
          onAdminLogin: () {},
          onSignOut: () {},
          sounds: fake,
        )));
        if (!admin) expect(find.text('Waiting for the admin to start a game…'), findsOneWidget);
        if (admin) expect(find.text('Start Game'), findsOneWidget);

        await tester.tap(find.byTooltip('Music and sound volume'));
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('Round music'), findsOneWidget, reason: admin ? 'admin' : 'player');
        expect(find.text('Sound effects'), findsOneWidget);

        await tester.drag(_slider('Round music'), const Offset(-400, 0));
        await tester.pump(const Duration(milliseconds: 500));
        expect(fake.musicVolume.value, 0);
        expect(fake.effectsVolume.value, 0.8);
        await tester.pumpWidget(Container());
      }

      // Without a sound player there is no volume control (nothing to set).
      await tester.pumpWidget(_wrap(WaitingScreen(
        isAdmin: false,
        onStart: () async {},
        onAdminLogin: () {},
        onSignOut: () {},
      )));
      expect(find.byTooltip('Music and sound volume'), findsNothing);
      expect(find.byTooltip('Leave'), findsOneWidget);
    });
  });

  testWidgets('ending a game says so when only saving the results failed', (tester) async {
    _desktop(tester);
    const game = Game(id: 'g', round: 3, isActive: true, results: {1: Answer.yes, 2: Answer.no});
    for (final (error, message) in [
      (ResultsNotSaved('permission-denied'),
          'The game ended, but its results could not be saved: permission-denied'),
      ('offline', 'Could not end the game: offline'),
    ]) {
      var calls = 0;
      await tester.pumpWidget(_wrap(_gameScreen(
        key: ValueKey(message),
        game: game,
        players: const [],
        myUid: 'admin',
        isAdmin: true,
        onEndGame: () async {
          calls++;
          throw error;
        },
      )));
      await tester.tap(find.text('End Game'));
      await tester.pumpAndSettle();
      await tester.tap(
          find.descendant(of: find.byType(AlertDialog), matching: find.text('End Game')));
      await tester.pumpAndSettle();
      expect(calls, 1);
      expect(find.text(message), findsOneWidget);
      await tester.pumpWidget(Container());
      await tester.pumpAndSettle();
    }
  });
}

/// The slider in the volume menu row labeled [label].
Finder _slider(String label) => find.descendant(
      of: find.ancestor(
        of: find.text(label),
        matching: find.byWidgetPredicate((w) => w.runtimeType.toString() == '_VolumeRow'),
      ),
      matching: find.byType(Slider),
    );
