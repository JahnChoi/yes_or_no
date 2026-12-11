import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';

import 'models.dart';
import 'screens/game_screen.dart';
import 'screens/leaderboard_screen.dart';
import 'screens/name_entry_screen.dart';
import 'services/auth_service.dart';
import 'services/game_service.dart';
import 'services/sounds/sounds.dart';
import 'theme.dart';
import 'widgets/admin_badge.dart';
import 'widgets/begin_mode_switch.dart';
import 'widgets/remove_player_button.dart';

class YesOrNoApp extends StatelessWidget {
  const YesOrNoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'YES or NO',
      debugShowCheckedModeBanner: false,
      theme: buildDarkTheme(),
      darkTheme: buildDarkTheme(),
      themeMode: ThemeMode.dark,
      scaffoldMessengerKey: scaffoldMessengerKey,
      // Any tap primes the end-of-game sounds so browsers allow them later.
      builder: (context, child) => Listener(
        behavior: HitTestBehavior.translucent,
        // iPhones count only a finger lifting as a tap that may start sound.
        onPointerDown: (_) => sounds.unlock(),
        onPointerUp: (_) => sounds.unlock(),
        child: child,
      ),
      home: AuthGate(auth: AuthService(), games: GameService()),
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: CircularProgressIndicator()));
}

/// Routes to name entry, the admin check, or the game based on who is signed in.
class AuthGate extends StatelessWidget {
  const AuthGate({super.key, required this.auth, required this.games});

  final AuthService auth;
  final GameService games;

  /// An admin signing out after a game has ended sends every player back to
  /// "Waiting for the admin to start a game". Signing out still happens if
  /// that write fails (e.g. offline).
  Future<void> _adminSignOut() async {
    await games.closeEndedGame().catchError((Object e) {
      showMessage('Could not reset the players’ screens: $e');
    });
    await auth.signOut();
  }

  Future<void> _adminLogin() async {
    try {
      final formerPlayer = await auth.signInAsAdmin();
      // A player who switches to admin should not stay behind on the scoreboard.
      if (formerPlayer != null) {
        await games.removeFromCurrentGame(formerPlayer).catchError((Object _) {});
      }
    } on NotAdminException catch (e) {
      showMessage('$e Ask the game owner to add you.');
    } on FirebaseAuthException catch (e) {
      const cancelled = {'popup-closed-by-user', 'cancelled-popup-request', 'user-cancelled'};
      if (!cancelled.contains(e.code)) showMessage('Admin login failed: ${e.message ?? e.code}');
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: auth.userChanges,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) return const _Loading();
        final user = snap.data;
        final nameEntry = NameEntryScreen(onJoin: auth.joinAsPlayer, onAdminLogin: _adminLogin);

        if (user == null) return nameEntry;

        if (AuthService.isGoogleUser(user)) {
          return _AdminGate(
            key: ValueKey('admin-${user.uid}'),
            user: user,
            auth: auth,
            builder: (isAdmin) => isAdmin
                ? GameSession(
                    uid: user.uid,
                    name: user.displayName ?? 'Admin',
                    isAdmin: true,
                    games: games,
                    onAdminLogin: _adminLogin,
                    onSignOut: _adminSignOut,
                  )
                : nameEntry,
          );
        }

        return _PlayerGate(
          key: ValueKey('player-${user.uid}'),
          uid: user.uid,
          auth: auth,
          builder: (name) => name == null
              ? nameEntry
              : GameSession(
                  uid: user.uid,
                  name: name,
                  isAdmin: false,
                  games: games,
                  onAdminLogin: _adminLogin,
                  onSignOut: auth.leaveAsPlayer,
                ),
        );
      },
    );
  }
}

class _AdminGate extends StatefulWidget {
  const _AdminGate({super.key, required this.user, required this.auth, required this.builder});

  final User user;
  final AuthService auth;
  final Widget Function(bool isAdmin) builder;

  @override
  State<_AdminGate> createState() => _AdminGateState();
}

class _AdminGateState extends State<_AdminGate> {
  late final Future<bool> _check = widget.auth.isAdmin(widget.user).then((ok) {
    // A Google account that is not on the allowlist never stays signed in.
    if (!ok) widget.auth.signOut();
    return ok;
  });

  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
        future: _check,
        builder: (context, snap) =>
            snap.hasData ? widget.builder(snap.data!) : const _Loading(),
      );
}

class _PlayerGate extends StatefulWidget {
  const _PlayerGate({super.key, required this.uid, required this.auth, required this.builder});

  final String uid;
  final AuthService auth;
  final Widget Function(String? name) builder;

  @override
  State<_PlayerGate> createState() => _PlayerGateState();
}

class _PlayerGateState extends State<_PlayerGate> {
  late final StreamSubscription<String?> _sub;
  bool _loaded = false;
  String? _name;

  @override
  void initState() {
    super.initState();
    _sub = widget.auth.nameOf(widget.uid).listen((name) {
      // The admin deleted this player's name: they were removed from the game.
      if (_name != null && name == null && !widget.auth.isLeaving) {
        showMessage('You were removed from the game by the admin.');
      }
      setState(() {
        _loaded = true;
        _name = name;
      });
    });
  }

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _loaded ? widget.builder(_name) : const _Loading();
}

/// Follows whichever game is current and shows the right screen for it.
class GameSession extends StatefulWidget {
  const GameSession({
    super.key,
    required this.uid,
    required this.name,
    required this.isAdmin,
    required this.games,
    required this.onAdminLogin,
    required this.onSignOut,
  });

  final String uid;
  final String name;
  final bool isAdmin;
  final GameService games;
  final VoidCallback onAdminLogin;

  /// Admin: sign out. Player: delete their name and anonymous account.
  final Future<void> Function() onSignOut;

  @override
  State<GameSession> createState() => _GameSessionState();
}

class _GameSessionState extends State<GameSession> {
  late final Stream<String?> _gameId = widget.games.currentGameId();

  /// Admin only: live value of the begin-each-round setting.
  StreamSubscription<bool>? _beginSub;
  bool _beginEachRound = false;

  @override
  void initState() {
    super.initState();
    if (widget.isAdmin) {
      _beginSub = widget.games
          .beginEachRound()
          .listen((v) => setState(() => _beginEachRound = v), onError: (Object _) {});
    }
  }

  @override
  void dispose() {
    _beginSub?.cancel();
    super.dispose();
  }

  ValueChanged<bool>? get _setBeginEachRound => widget.isAdmin
      ? (v) => widget.games
          .setBeginEachRound(v)
          .catchError((Object e) => showMessage('Could not change the setting: $e'))
      : null;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<String?>(
      stream: _gameId,
      builder: (context, snap) {
        if (snap.hasError) return _Message(text: 'Could not load the game.\n${snap.error}');
        if (snap.connectionState == ConnectionState.waiting) return const _Loading();
        final id = snap.data;
        if (id == null) {
          return _NoGameScreen(
            isAdmin: widget.isAdmin,
            onStart: widget.games.startGame,
            onAdminLogin: widget.onAdminLogin,
            onSignOut: widget.onSignOut,
            beginEachRound: _beginEachRound,
            onBeginEachRoundChanged: _setBeginEachRound,
          );
        }
        return _GameView(
          key: ValueKey(id),
          gameId: id,
          session: widget,
          beginEachRound: _beginEachRound,
          onBeginEachRoundChanged: _setBeginEachRound,
        );
      },
    );
  }
}

class _GameView extends StatefulWidget {
  const _GameView({
    super.key,
    required this.gameId,
    required this.session,
    required this.beginEachRound,
    required this.onBeginEachRoundChanged,
  });

  final String gameId;
  final GameSession session;
  final bool beginEachRound;
  final ValueChanged<bool>? onBeginEachRoundChanged;

  @override
  State<_GameView> createState() => _GameViewState();
}

class _GameViewState extends State<_GameView> {
  late final StreamSubscription<Game?> _gameSub;
  late final StreamSubscription<List<Player>> _playersSub;
  Game? _game;
  List<Player> _players = const [];
  bool _loaded = false;
  bool _joinRequested = false;
  Object? _error;

  GameSession get s => widget.session;
  GameService get games => s.games;

  @override
  void initState() {
    super.initState();
    _gameSub = games.game(widget.gameId).listen((game) {
      setState(() {
        _game = game;
        _loaded = true;
      });
      if (!s.isAdmin && game != null && game.isActive && !_joinRequested) {
        _joinRequested = true;
        games.ensureJoined(widget.gameId, s.uid, s.name).catchError((Object e) {
          _joinRequested = false;
          showMessage('Could not join the game: $e');
        });
      }
    }, onError: (Object e) => setState(() => _error = e));
    _playersSub = games.players(widget.gameId).listen(
          (players) => setState(() => _players = players),
          onError: (Object e) => setState(() => _error = e),
        );
  }

  @override
  void dispose() {
    _gameSub.cancel();
    _playersSub.cancel();
    super.dispose();
  }

  RemovePlayer? get _removePlayer =>
      s.isAdmin ? (player) => games.removePlayer(widget.gameId, player.uid) : null;

  /// Players are removed from the game (scoreboard and final leaderboard)
  /// before their account is deleted; admins simply sign out.
  Future<void> _leave() async {
    if (s.isAdmin) return s.onSignOut();
    if (!await _confirmLeave(context)) return;
    try {
      await games.leaveGame(widget.gameId, s.uid);
    } catch (e) {
      showMessage('Could not leave the game: $e');
      return;
    }
    await s.onSignOut();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) return _Message(text: 'Something went wrong.\n$_error');
    if (!_loaded) return const _Loading();
    final game = _game;
    if (game == null) {
      return _NoGameScreen(
        isAdmin: s.isAdmin,
        onStart: games.startGame,
        onAdminLogin: s.onAdminLogin,
        onSignOut: _leave,
        beginEachRound: widget.beginEachRound,
        onBeginEachRoundChanged: widget.onBeginEachRoundChanged,
      );
    }

    if (!game.isActive) {
      return LeaderboardScreen(
        game: game,
        players: _players,
        myUid: s.uid,
        isAdmin: s.isAdmin,
        onNewGame: games.startGame,
        onSignOut: _leave,
        onRemovePlayer: _removePlayer,
        beginEachRound: widget.beginEachRound,
        onBeginEachRoundChanged: widget.onBeginEachRoundChanged,
        sounds: sounds,
      );
    }

    return GameScreen(
      game: game,
      players: _players,
      myUid: s.uid,
      isAdmin: s.isAdmin,
      onAnswer: (answer, timing) => s.isAdmin || timing == null
          ? games.revealAnswer(widget.gameId, game.round, answer)
          : games.submitAnswer(widget.gameId, s.uid, game.round, answer,
              elapsedMs: timing.elapsedMs, changes: timing.changes),
      onEndGame: () => games.endGame(widget.gameId),
      onAdminLogin: s.onAdminLogin,
      onSignOut: _leave,
      onRemovePlayer: _removePlayer,
      onBeginRound: s.isAdmin ? () => games.beginRound(widget.gameId, game.round) : null,
      beginEachRound: widget.beginEachRound,
      onBeginEachRoundChanged: widget.onBeginEachRoundChanged,
      sounds: sounds,
    );
  }
}

Future<bool> _confirmLeave(BuildContext context) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Leave the game?'),
      content: const Text("You'll be removed from the scoreboard and leaderboard, "
          'and your score will be lost.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Stay')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Leave')),
      ],
    ),
  );
  return ok ?? false;
}

class _NoGameScreen extends StatefulWidget {
  const _NoGameScreen({
    required this.isAdmin,
    required this.onStart,
    required this.onAdminLogin,
    required this.onSignOut,
    this.beginEachRound = false,
    this.onBeginEachRoundChanged,
  });

  final bool isAdmin;
  final Future<void> Function() onStart;
  final VoidCallback onAdminLogin;
  final VoidCallback onSignOut;
  final bool beginEachRound;
  final ValueChanged<bool>? onBeginEachRoundChanged;

  @override
  State<_NoGameScreen> createState() => _NoGameScreenState();
}

class _NoGameScreenState extends State<_NoGameScreen> {
  bool _busy = false;

  Future<void> _start() async {
    setState(() => _busy = true);
    try {
      await widget.onStart();
    } catch (e) {
      showMessage('Could not start the game: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: Stack(
          children: [
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.isAdmin) ...[
                    const AdminBadge(),
                    const SizedBox(height: 24),
                    BeginModeSwitch(
                      value: widget.beginEachRound,
                      onChanged: widget.onBeginEachRoundChanged,
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 56,
                      child: FilledButton.icon(
                        onPressed: _busy ? null : _start,
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: const Text('Start Game', style: TextStyle(fontSize: 20)),
                      ),
                    ),
                  ] else ...[
                    const CircularProgressIndicator(),
                    const SizedBox(height: 24),
                    Text('Waiting for the admin to start a game…', style: text.titleMedium),
                  ],
                ],
              ),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: IconButton(
                tooltip: widget.isAdmin ? 'Sign out' : 'Leave',
                onPressed: widget.onSignOut,
                icon: const Icon(Icons.logout_rounded),
              ),
            ),
            if (!widget.isAdmin)
              Positioned(
                right: 8,
                bottom: 8,
                child: AdminLoginButton(onPressed: widget.onAdminLogin),
              ),
          ],
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(text, textAlign: TextAlign.center),
          ),
        ),
      );
}
