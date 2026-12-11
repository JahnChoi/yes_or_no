import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yes_or_no/models.dart';
import 'package:yes_or_no/screens/game_screen.dart';
import 'package:yes_or_no/screens/name_entry_screen.dart';
import 'package:yes_or_no/theme.dart';

Widget _wrap(Widget child) => MaterialApp(
      theme: buildDarkTheme(),
      scaffoldMessengerKey: scaffoldMessengerKey,
      home: child,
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

  testWidgets('player sees round, YES/NO buttons and scores; no End Game', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final game = Game(
      id: 'g',
      round: 3,
      isActive: true,
      results: const {1: Answer.yes, 2: Answer.no},
    );
    final players = [
      const Player(uid: 'me', name: 'Sam', answers: {1: Answer.yes, 2: Answer.no, 3: Answer.yes}),
      const Player(uid: 'b', name: 'Alex', answers: {1: Answer.no}),
    ];
    Answer? picked;

    await tester.pumpWidget(_wrap(GameScreen(
      game: game,
      players: players,
      myUid: 'me',
      isAdmin: false,
      onAnswer: (a) async => picked = a,
      onEndGame: () async {},
      onAdminLogin: () {},
      onSignOut: () {},
    )));

    expect(find.text('Round 3'), findsOneWidget);
    expect(find.text('YES'), findsOneWidget);
    expect(find.text('NO'), findsOneWidget);
    expect(find.text('End Game'), findsNothing);
    expect(find.text('ADMIN'), findsNothing);
    expect(find.text('Sam (you)'), findsOneWidget);

    await tester.tap(find.text('NO'));
    await tester.pump();
    expect(picked, Answer.no);
  });

  testWidgets('admin can remove a player after confirming; players cannot', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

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
          onAnswer: (_) async {},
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

  test('standings share rank on ties', () {
    const game = Game(id: 'g', round: 3, isActive: false, results: {1: Answer.yes, 2: Answer.no});
    final s = standingsFor(game, const [
      Player(uid: 'a', name: 'A', answers: {1: Answer.yes, 2: Answer.no}),
      Player(uid: 'b', name: 'B', answers: {1: Answer.yes}),
      Player(uid: 'c', name: 'C', answers: {2: Answer.no}),
      Player(uid: 'd', name: 'D', answers: {}),
    ]);
    expect([for (final x in s) x.score], [2, 1, 1, 0]);
    expect([for (final x in s) x.rank], [1, 2, 2, 4]);
  });
}
