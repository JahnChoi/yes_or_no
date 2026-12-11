import 'sounds_stub.dart' if (dart.library.js_interop) 'sounds_web.dart' as platform;

/// The end-of-game sounds in `web/sounds/` (made by `tool/make_sounds.py`).
enum ResultSound { victory, defeat }

/// Plays the end-of-game sounds. On the web this uses HTML audio; elsewhere
/// (including widget tests) it does nothing.
abstract class SoundPlayer {
  /// Browsers only let a page play sound after the person has interacted
  /// with it, and iOS Safari only for audio first started during a tap.
  /// Call this from any tap; it primes the sounds once, silently.
  void unlock();

  void play(ResultSound sound);
}

/// The app's one sound player.
final SoundPlayer sounds = platform.createSoundPlayer();
