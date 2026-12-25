import 'dart:js_interop';
import 'package:web/web.dart' as web;

class DafeiyuVoicePlayer {
  web.HTMLAudioElement? _audio;
  bool _disposed = false;
  bool get available => !_disposed;

  Future<bool> play(String asset) async {
    if (_disposed) return false;
    stop();
    final audio = web.HTMLAudioElement();
    _audio = audio;
    try {
      audio.src = Uri.base.resolve('assets/$asset').toString();
      await audio.play().toDart;
      return identical(_audio, audio);
    } catch (_) {
      if (identical(_audio, audio)) stop();
      return false;
    }
  }

  void stop() {
    final audio = _audio;
    if (audio == null) return;
    _audio = null;
    audio.pause();
    audio.removeAttribute('src');
    audio.load();
  }

  void dispose() {
    _disposed = true;
    stop();
  }
}
