import 'dart:js_interop';

import 'package:web/web.dart' as web;

web.AudioContext? _context;

web.AudioContext get _audio => _context ??= web.AudioContext();

/// Browsers keep a page silent until it has been clicked once.
bool chimeReady() {
  try {
    return _audio.state == 'running';
  } catch (_) {
    return false;
  }
}

Future<void> unlockChime() async {
  if (!chimeReady()) await _audio.resume().toDart;
}

/// A friendly three-note bell, played twice. Made in the browser, so there is
/// no sound file to download.
void playChime() {
  final audio = _audio;
  const notes = [(783.99, .0), (987.77, .16), (1318.51, .32)];
  for (final start in const [.05, 1.05]) {
    for (final (pitch, delay) in notes) {
      final at = audio.currentTime + start + delay;
      final tone = audio.createOscillator()
        ..type = 'sine'
        ..frequency.value = pitch;
      final volume = audio.createGain();
      volume.gain
        ..setValueAtTime(.0001, at)
        ..exponentialRampToValueAtTime(.4, at + .015)
        ..exponentialRampToValueAtTime(.0001, at + .7);
      tone.connect(volume);
      volume.connect(audio.destination);
      tone
        ..start(at)
        ..stop(at + .75);
    }
  }
}
