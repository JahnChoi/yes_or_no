import 'package:flutter/foundation.dart';

import 'sounds.dart';

SoundPlayer createSoundPlayer() => _SilentSoundPlayer();

class _SilentSoundPlayer implements SoundPlayer {
  final _music = ValueNotifier<double>(1);
  final _effects = ValueNotifier<double>(1);

  @override
  ValueListenable<double> get musicVolume => _music;

  @override
  void setMusicVolume(double value) => _music.value = value.clamp(0.0, 1.0);

  @override
  ValueListenable<double> get effectsVolume => _effects;

  @override
  void setEffectsVolume(double value) => _effects.value = value.clamp(0.0, 1.0);

  @override
  void unlock() {}

  @override
  void play(GameSound sound) {}

  @override
  void startMusic() {}

  @override
  void stopMusic() {}
}
