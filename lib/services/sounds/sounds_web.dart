import 'dart:async';
import 'dart:js_interop';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;

import 'sounds.dart';

SoundPlayer createSoundPlayer() => _WebSoundPlayer();

/// Loudness of each sound at full master volume; the music sits under the
/// effects so the dings stay audible over it.
const _level = {
  GameSound.victory: 0.8,
  GameSound.defeat: 0.8,
  GameSound.answered: 0.6,
  GameSound.changed: 0.6,
  GameSound.roundWin: 0.7,
  GameSound.roundLoss: 0.7,
};

const _file = {
  GameSound.victory: 'victory.wav',
  GameSound.defeat: 'defeat.wav',
  GameSound.answered: 'answered.wav',
  GameSound.changed: 'changed.wav',
  GameSound.roundWin: 'round_win.mp3',
  GameSound.roundLoss: 'round_loss.mp3',
};

/// Clips that fade to silence at their end: [end] is where the sound itself
/// ends (in seconds; null for the end of the file), [fade] how long the fade
/// before it lasts. round_loss.mp3 is silent after 2.75 s, so it stops there.
const _fadesOut = {
  GameSound.roundWin: (end: null, fade: 1.5),
  GameSound.roundLoss: (end: 2.75, fade: 1.0),
};
const _musicLevel = 0.35;
const _storageKey = 'yes_or_no.volume';

class _WebSoundPlayer implements SoundPlayer {
  _WebSoundPlayer() {
    final saved = double.tryParse(
      web.window.localStorage.getItem(_storageKey) ?? '',
    );
    if (saved != null) _volume.value = saved.clamp(0.0, 1.0);
    _applyVolume();
  }

  // Relative URLs resolve against the page's <base href>, e.g. /yes_or_no/.
  final _audio = {
    for (final s in GameSound.values)
      s: web.HTMLAudioElement()
        ..src = 'sounds/${_file[s]}'
        ..preload = 'auto',
  };
  final _music = web.HTMLAudioElement()
    ..src = 'sounds/round_music.mp3'
    ..preload = 'auto'
    ..loop = true;

  final _volume = ValueNotifier<double>(0.8);
  bool _unlocked = false;
  bool _musicOn = false;

  /// Running while the music fades out; it owns the music's volume until done.
  Timer? _fade;

  /// Running while a [_fadesOut] clip plays; each owns its clip's volume.
  final _clipFades = <GameSound, Timer>{};

  Iterable<web.HTMLAudioElement> get _all => [..._audio.values, _music];

  void _applyVolume() {
    final v = _volume.value;
    for (final e in _audio.entries) {
      if (!_clipFades.containsKey(e.key)) e.value.volume = _level[e.key]! * v;
    }
    if (_fade == null) _music.volume = _musicLevel * v;
  }

  @override
  ValueListenable<double> get volume => _volume;

  @override
  void setVolume(double value) {
    _volume.value = value.clamp(0.0, 1.0);
    _applyVolume();
    web.window.localStorage.setItem(_storageKey, '${_volume.value}');
  }

  @override
  void unlock() {
    if (_unlocked) return;
    _unlocked = true;
    for (final a in _all) {
      if (a == _music && _musicOn) {
        // The round is already on (e.g. the page was reloaded mid-round, so
        // the first attempt was blocked): start it for real during this tap.
        _start(a);
        continue;
      }
      a.muted = true;
      a.play().toDart.then(
        (_) {
          if (a == _music && _musicOn) {
            a.muted = false; // the round began while priming: keep playing
            return;
          }
          a.pause();
          a.currentTime = 0;
          a.muted = false;
        },
        onError: (Object _) {
          a.muted = false;
        },
      );
    }
  }

  void _start(web.HTMLAudioElement a) {
    a.muted = false;
    a.currentTime = 0;
    // A browser that still blocks sound just stays quiet.
    a.play().toDart.then((_) {}, onError: (Object _) {});
  }

  @override
  void play(GameSound sound) {
    if (_volume.value == 0) return;
    final a = _audio[sound]!;
    _clipFades.remove(sound)?.cancel();
    a.volume = _level[sound]! * _volume.value;
    _start(a);
    if (_fadesOut[sound] case final shape?) {
      _fadeEnd(sound, a, shape.end, shape.fade);
    }
  }

  /// Eases [a] down to silence over the [fadeS] seconds before [endS] (or the
  /// end of the file), then stops it there.
  void _fadeEnd(
    GameSound sound,
    web.HTMLAudioElement a,
    double? endS,
    double fadeS,
  ) {
    _clipFades[sound] = Timer.periodic(const Duration(milliseconds: 50), (t) {
      final full = _level[sound]! * _volume.value;
      // duration is NaN until the file's metadata has loaded.
      final end = endS == null ? a.duration : math.min(endS, a.duration);
      final remaining = end - a.currentTime;
      if (a.paused || a.ended || remaining <= 0) {
        t.cancel();
        _clipFades.remove(sound);
        a.pause();
        a.volume = full; // ready for next time
        return;
      }
      if (remaining.isNaN || remaining >= fadeS) {
        a.volume = full; // also follows the slider before the fade starts
        return;
      }
      // Equal-power curve, like the music fade.
      a.volume = full * math.sin(math.max(0, remaining) / fadeS * math.pi / 2);
    });
  }

  @override
  void startMusic() {
    _fade?.cancel();
    _fade = null;
    _music.volume = _musicLevel * _volume.value;
    _musicOn = true;
    _start(_music);
  }

  @override
  void stopMusic() {
    _musicOn = false;
    _fade?.cancel();
    if (_music.paused) {
      _fade = null;
      return;
    }
    // Driven by elapsed time, not tick count: background tabs run timers
    // as rarely as once a second, and the fade must still end on time.
    final clock = Stopwatch()..start();
    _fade = Timer.periodic(const Duration(milliseconds: 50), (timer) {
      final done = clock.elapsedMilliseconds / musicFade.inMilliseconds;
      if (done >= 1) {
        timer.cancel();
        _fade = null;
        _music.pause();
        _music.volume = _musicLevel * _volume.value; // ready for next round
        return;
      }
      // Equal-power curve: eases out smoothly instead of dropping off.
      _music.volume =
          _musicLevel * _volume.value * math.cos(done * math.pi / 2);
    });
  }
}
