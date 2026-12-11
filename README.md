# YES or NO

A real-time party game: everyone guesses YES or NO, the admin's pick is the right answer.

**Play:** https://jahnchoi.com/yes_or_no/

## How it works

- **Players** enter a name (Firebase anonymous auth) and pick YES or NO each round. They can change their pick until the admin reveals.
- **Admin** signs in with Google via the small *Admin Login* button. Only Google accounts listed in the Firestore `admins` collection get admin rights. The admin's YES/NO press resolves the round: every player instantly sees *Correct!* / *Wrong* / *No answer*, scores update and the round counter advances.
- **Leave** removes a player from the scoreboard (or the final leaderboard) and deletes their name and anonymous account.
- **Remove player** (admin only, person icon on each scoreboard/leaderboard row) clears out players who closed their tab without leaving; if their tab is still open they're sent back to name entry. A player who switches to admin is removed from the game automatically.
- **Begin each round** (admin switch, on the game screen and before a game): when on, every round waits until the admin clicks **Begin Round N**; players see *Waiting for the admin to begin…* and can't answer yet. Flipping it mid-game takes effect from the next round.
- **Answer timing:** each player's time to answer is measured on their own device, from the moment the round becomes clickable on their screen to their latest pick, to the millisecond. Changing a pick counts as an **answer change** and resets the time to the new pick.
- **End Game** (admin only) sends everyone to the final leaderboard with the total rounds played. The winner (first place with at least one correct answer; ties included) gets a confetti shower and a congratulations card. Devices set to reduce motion get the card without the confetti. When the admin signs out after a game has ended, every player's screen goes back to *Waiting for the admin to start a game…*. Signing out mid-game leaves the game running. The admin can start a new game from there; players rejoin automatically.

Scores are not stored; each is the count of rounds where a player's answer matched the admin's. The leaderboard ranks by correct answers, then by faster average time. Each row shows the average time, unanswered rounds (since the player joined) and total answer changes, and expands to show per-round pick, time and changes.

## Firestore

| Path | Contents |
| --- | --- |
| `admins/{email}` | Admin allowlist (doc ID = Google account email) |
| `users/{uid}` | `{ name }` |
| `meta/state` | `{ currentGameId, beginEachRound }` |
| `games/{id}` | `{ round, status, roundStarted, results: { "<round>": "yes" \| "no" } }` |
| `games/{id}/players/{uid}` | `{ name, answers: { "<round>": "yes" \| "no" }, times: { "<round>": ms }, changes: { "<round>": n }, joinedAt, joinedRound }` |

Security rules live in [`firestore.rules`](firestore.rules). Players can only answer the game's current round, and only once it has begun, so answers lock the moment the admin reveals. Times must be whole milliseconds (0–1 h), and the change counter must start at 0 and go up by exactly 1 per switch. Times come from the player's browser, so a determined player could fake theirs.

### Adding an admin

Firebase console → Firestore → `admins` collection → add a document whose **Document ID is the Google account email** (any field, e.g. `role: "admin"`).

## Development

```sh
flutter run -d chrome           # run locally
flutter test                    # widget tests
firebase deploy --only firestore  # deploy rules
cd rules_test && npm install && npm test   # security-rule tests (Firestore emulator, needs Java)

# Run the app against local emulators instead of production (needs Java):
firebase emulators:start --only auth,firestore
flutter run -d chrome --dart-define=USE_EMULATORS=true
```

Pushing to `main` builds and deploys to GitHub Pages via `.github/workflows/deploy.yml`.
