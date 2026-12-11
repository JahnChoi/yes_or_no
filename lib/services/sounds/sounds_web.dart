import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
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

/// This deploy's version (--dart-define=BUILD=...), added to the sound URLs
/// so a new deploy's sounds aren't served from a stale cache.
const _build = String.fromEnvironment('BUILD');
const _musicKey = 'yes_or_no.musicVolume';
const _effectsKey = 'yes_or_no.effectsVolume';

/// Before music and effects had their own sliders, one volume set both.
const _oldKey = 'yes_or_no.volume';

/// One <audio> element and its loudness.
///
/// Loudness is set through a Web Audio gain node once the page's AudioContext
/// is running, because iOS Safari ignores an element's `volume` (it is
/// read-only there, always 1); until then, and in browsers without Web Audio,
/// it falls back to `volume`.
class _Voice {
  _Voice(String file, this.level, {bool loop = false})
    : el = web.HTMLAudioElement()
        // Relative URLs resolve against the page's <base href>, /yes_or_no/.
        ..src = _build.isEmpty ? 'sounds/$file' : 'sounds/$file?v=$_build'
        ..preload = 'auto'
        ..loop = loop;

  final web.HTMLAudioElement el;

  /// Loudness at full master volume.
  final double level;

  /// Share of [level] a fade leaves, 0..1.
  double k = 1;

  /// Silenced while it is being primed.
  bool silent = false;

  web.GainNode? gain;

  /// An audible play() has been allowed, so later plays will be too.
  bool unlocked = false;

  /// Bumped by each real play, so a priming in flight leaves it alone.
  int token = 0;
}

class _WebSoundPlayer implements SoundPlayer {
  _WebSoundPlayer() {
    double? saved(String key) {
      final v = double.tryParse(web.window.localStorage.getItem(key) ?? '');
      return v?.clamp(0.0, 1.0);
    }

    final old = saved(_oldKey);
    _musicVolume.value = saved(_musicKey) ?? old ?? 0.8;
    _effectsVolume.value = saved(_effectsKey) ?? old ?? 0.8;
    _applyVolume();
  }

  final _audio = {
    for (final s in GameSound.values) s: _Voice(_file[s]!, _level[s]!),
  };
  final _music = _Voice('round_music.mp3', _musicLevel, loop: true);

  final _musicVolume = ValueNotifier<double>(0.8);
  final _effectsVolume = ValueNotifier<double>(0.8);
  bool _musicOn = false;

  web.AudioContext? _ctx;
  bool _ctxTried = false;
  bool _routed = false;

  /// Running while the music fades out; it owns the music's [_Voice.k].
  Timer? _fade;

  /// Running while a [_fadesOut] clip plays; each owns its clip's [_Voice.k].
  final _clipFades = <GameSound, Timer>{};

  Iterable<_Voice> get _all => [..._audio.values, _music];

  /// Sets [v]'s loudness: its slider (music or effects) x its level x its
  /// fade share.
  /// Gain changes glide over 60 ms so slider moves and fade steps don't click.
  void _set(_Voice v, {bool instant = false}) {
    final slider = identical(v, _music) ? _musicVolume : _effectsVolume;
    final target = v.silent ? 0.0 : v.level * slider.value * v.k;
    final g = v.gain;
    if (g == null) {
      v.el.volume = target.clamp(0.0, 1.0);
      return;
    }
    final p = g.gain;
    final now = _ctx!.currentTime;
    p.cancelScheduledValues(now);
    if (instant) {
      p.setValueAtTime(target, now);
    } else {
      p.setValueAtTime(p.value, now);
      p.linearRampToValueAtTime(target, now + 0.06);
    }
  }

  void _applyVolume() {
    for (final v in _all) {
      _set(v);
    }
  }

  @override
  ValueListenable<double> get musicVolume => _musicVolume;

  @override
  void setMusicVolume(double value) =>
      _setSlider(_musicVolume, _musicKey, value);

  @override
  ValueListenable<double> get effectsVolume => _effectsVolume;

  @override
  void setEffectsVolume(double value) =>
      _setSlider(_effectsVolume, _effectsKey, value);

  void _setSlider(ValueNotifier<double> slider, String key, double value) {
    slider.value = value.clamp(0.0, 1.0);
    _applyVolume();
    web.window.localStorage.setItem(key, '${slider.value}');
  }

  /// Called on every pointer press and release: browsers allow sound only
  /// from a tap (on touch screens, the release), so this resumes the audio
  /// context and primes each sound until every one is allowed.
  @override
  void unlock() {
    _ensureContext();
    final ctx = _ctx;
    if (ctx != null && ctx.state != 'running') {
      ctx.resume().toDart.then((_) => _route(), onError: (Object _) {});
    } else if (ctx != null) {
      _route();
    }
    for (final v in _all) {
      if (!v.unlocked) _prime(v);
    }
  }

  void _ensureContext() {
    if (_ctxTried) return;
    _ctxTried = true;
    try {
      _ctx = web.AudioContext();
    } catch (_) {
      return; // no Web Audio: element volume it is
    }
    // iOS mutes Web Audio with the silent switch unless the page asks for
    // media playback, which plain <audio> always got (Safari 16.4+).
    final nav = web.window.navigator as JSObject;
    final session = nav['audioSession'];
    if (session != null && session.isA<JSObject>()) {
      (session as JSObject)['type'] = 'playback'.toJS;
    }
  }

  /// Sends every element through its own gain node, once the context runs
  /// (before that, a routed element would be silent).
  void _route() {
    final ctx = _ctx;
    if (_routed || ctx == null || ctx.state != 'running') return;
    _routed = true;
    for (final v in _all) {
      try {
        final g = ctx.createGain();
        ctx.createMediaElementSource(v.el).connect(g);
        g.connect(ctx.destination);
        v.gain = g;
        v.el.volume = 1;
        v.unlocked = false; // re-prove it through the gain node
        _set(v, instant: true);
      } catch (_) {
        // This element keeps using its own volume.
      }
    }
  }

  /// Plays [v] silently and stops it, so a later play is allowed. Through a
  /// gain node it plays unmuted at gain 0, which only succeeds if the
  /// browser really allows sound; otherwise it is muted.
  void _prime(_Voice v) {
    if (!v.el.paused) {
      if (!v.el.muted && !v.silent) v.unlocked = true;
      return;
    }
    if (v == _music && _musicOn) {
      // The round is already on (e.g. the page was reloaded mid-round, so
      // the first attempt was blocked): start it for real during this tap.
      _start(v);
      return;
    }
    final token = ++v.token;
    final viaGain = v.gain != null;
    if (viaGain) {
      v.silent = true;
      _set(v, instant: true);
    } else {
      v.el.muted = true;
    }
    void restore() {
      v.silent = false;
      v.el.muted = false;
      _set(v, instant: true);
    }

    v.el.play().toDart.then(
      (_) {
        if (v.token != token) return; // a real play took over
        v.el.pause();
        v.el.currentTime = 0;
        if (viaGain || _ctx == null) v.unlocked = true;
        restore();
      },
      onError: (Object _) {
        if (v.token == token) restore();
      },
    );
  }

  void _start(_Voice v) {
    v.token++;
    v.silent = false;
    v.el.muted = false;
    _set(v, instant: true);
    v.el.currentTime = 0;
    // A browser that still blocks sound just stays quiet.
    v.el.play().toDart.then((_) {
      if (v.gain != null || _ctx == null) v.unlocked = true;
    }, onError: (Object _) {});
  }

  @override
  void play(GameSound sound) {
    if (_effectsVolume.value == 0) return;
    final v = _audio[sound]!;
    _clipFades.remove(sound)?.cancel();
    v.k = 1;
    _start(v);
    if (_fadesOut[sound] case final shape?) {
      _fadeEnd(sound, v, shape.end, shape.fade);
    }
  }

  /// Eases [v] down to silence over the [fadeS] seconds before [endS] (or the
  /// end of the file), then stops it there.
  void _fadeEnd(GameSound sound, _Voice v, double? endS, double fadeS) {
    final a = v.el;
    _clipFades[sound] = Timer.periodic(const Duration(milliseconds: 50), (t) {
      // duration is NaN until the file's metadata has loaded.
      final end = endS == null ? a.duration : math.min(endS, a.duration);
      final remaining = end - a.currentTime;
      if (a.paused || a.ended || remaining <= 0) {
        t.cancel();
        _clipFades.remove(sound);
        a.pause();
        v.k = 1; // ready for next time
        _set(v, instant: true);
        return;
      }
      if (remaining.isNaN || remaining >= fadeS) return;
      // Equal-power curve, like the music fade.
      v.k = math.sin(math.max(0, remaining) / fadeS * math.pi / 2);
      _set(v);
    });
  }

  @override
  void startMusic() {
    _fade?.cancel();
    _fade = null;
    _music.k = 1;
    _musicOn = true;
    _start(_music);
  }

  @override
  void stopMusic() {
    _musicOn = false;
    _fade?.cancel();
    if (_music.el.paused) {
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
        _music.el.pause();
        _music.k = 1; // ready for next round
        _set(_music, instant: true);
        return;
      }
      // Equal-power curve: eases out smoothly instead of dropping off.
      _music.k = math.cos(done * math.pi / 2);
      _set(_music);
    });
  }
}
