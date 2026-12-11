# YES or NO

A real-time party game: everyone guesses YES or NO, the admin's pick is the right answer.

**Play:** https://jahnchoi.com/yes_or_no/

## How it works

- **Players** enter a name (Firebase anonymous auth) and pick YES or NO each round. They can change their pick until the admin reveals.
- **Admin** signs in with Google via the small *Admin Login* button. Only Google accounts listed in the Firestore `admins` collection get admin rights. The admin's YES/NO press resolves the round: every player instantly sees *Correct!* / *Wrong* / *No answer*, scores update and the round counter advances.
- **Leave** removes a player from the scoreboard (or the final leaderboard) and deletes their name and anonymous account.
- **Remove player** (admin only, person icon on each scoreboard/leaderboard row) clears out players who closed their tab without leaving; if their tab is still open they're sent back to name entry. A player who switches to admin is removed from the game automatically.
- **End Game** (admin only) sends everyone to the final leaderboard with the total rounds played. The admin can start a new game from there; players rejoin automatically.

Scores are not stored; each is the count of rounds where a player's answer matched the admin's.

## Firestore

| Path | Contents |
| --- | --- |
| `admins/{email}` | Admin allowlist (doc ID = Google account email) |
| `users/{uid}` | `{ name }` |
| `meta/state` | `{ currentGameId }` |
| `games/{id}` | `{ round, status, results: { "<round>": "yes" \| "no" } }` |
| `games/{id}/players/{uid}` | `{ name, answers: { "<round>": "yes" \| "no" }, joinedAt }` |

Security rules live in [`firestore.rules`](firestore.rules). Players can only answer the game's current round, so answers lock the moment the admin reveals.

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
