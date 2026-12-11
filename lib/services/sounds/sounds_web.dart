import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'sounds.dart';

SoundPlayer createSoundPlayer() => _WebSoundPlayer();

class _WebSoundPlayer implements SoundPlayer {
  // Relative URLs resolve against the page's <base href>, e.g. /yes_or_no/.
  final _audio = {
    for (final s in ResultSound.values)
      s: web.HTMLAudioElement()
        ..src = 'sounds/${s.name}.wav'
        ..preload = 'auto'
        ..volume = 0.8,
  };
  bool _unlocked = false;

  @override
  void unlock() {
    if (_unlocked) return;
    _unlocked = true;
    for (final a in _audio.values) {
      a.muted = true;
      a.play().toDart.then(
        (_) {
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

  @override
  void play(ResultSound sound) {
    final a = _audio[sound]!;
    a.muted = false;
    a.currentTime = 0;
    // A browser that still blocks sound just stays quiet.
    a.play().toDart.then((_) {}, onError: (Object _) {});
  }
}
