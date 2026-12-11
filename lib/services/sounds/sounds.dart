import 'package:flutter/foundation.dart';

import 'sounds_stub.dart'
    if (dart.library.js_interop) 'sounds_web.dart'
    as platform;

/// Short sound effects in `web/sounds/` (the .wav ones are made by
/// `tool/make_sounds.py`).
enum GameSound {
  /// The winner, when the leaderboard appears.
  victory,

  /// Everyone else, when the leaderboard appears.
  defeat,

  /// Any player locks in an answer (everyone hears it).
  answered,

  /// Any player switches their answer mid-round (everyone hears it).
  changed,

  /// The crowd cheers for a player who got the revealed round right
  /// (`round_win.mp3`, faded out at the end).
  roundWin,

  /// The crowd gasps for a player who got the revealed round wrong
  /// (`round_loss.mp3`, faded out at the end).
  roundLoss,
}

/// Plays the game's sound effects and the looping round music. The music and
/// the effects each have their own volume (0 mutes them). On the web this uses
/// HTML audio; elsewhere (including widget tests) it is silent.
abstract class SoundPlayer {
  /// Round music volume, 0..1, remembered on this device.
  ValueListenable<double> get musicVolume;
  void setMusicVolume(double value);

  /// Volume of every other sound (dings, cheers, gasps, victory and defeat),
  /// 0..1, remembered on this device.
  ValueListenable<double> get effectsVolume;
  void setEffectsVolume(double value);

  /// Browsers only let a page play sound after the person has interacted
  /// with it, and iOS Safari only for audio first started during a tap.
  /// Call this on every pointer press and release; it resumes audio and
  /// primes each sound silently until they are all allowed.
  void unlock();

  void play(GameSound sound);

  /// Starts the round music from the beginning, looping until [stopMusic].
  void startMusic();

  /// Fades the round music out over [musicFade], then stops it.
  void stopMusic();
}

/// How long the round music takes to fade out when a round ends.
const musicFade = Duration(milliseconds: 1500);

/// The app's one sound player.
final SoundPlayer sounds = platform.createSoundPlayer();
