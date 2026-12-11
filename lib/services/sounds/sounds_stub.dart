import 'package:flutter/foundation.dart';

import 'sounds.dart';

SoundPlayer createSoundPlayer() => _SilentSoundPlayer();

class _SilentSoundPlayer implements SoundPlayer {
  final _volume = ValueNotifier<double>(1);

  @override
  ValueListenable<double> get volume => _volume;

  @override
  void setVolume(double value) => _volume.value = value.clamp(0.0, 1.0);

  @override
  void unlock() {}

  @override
  void play(GameSound sound) {}

  @override
  void startMusic() {}

  @override
  void stopMusic() {}
}
