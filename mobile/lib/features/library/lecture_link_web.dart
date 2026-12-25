import 'package:web/web.dart' as web;

/// Let the reader use its own scoped, same-origin cookie. Preserve the active
/// practice tab when possible and fall back to navigation if popups are blocked.
void openLecture(String path) {
  final reader = web.window.open(path, '_blank');
  if (reader == null) {
    web.window.location.assign(path);
  } else {
    reader.opener = null;
  }
}
