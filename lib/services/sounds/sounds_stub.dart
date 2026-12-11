import 'sounds.dart';

SoundPlayer createSoundPlayer() => _SilentSoundPlayer();

class _SilentSoundPlayer implements SoundPlayer {
  @override
  void unlock() {}

  @override
  void play(ResultSound sound) {}
}
