import 'package:web/web.dart' as web;

/// Keep the active study session in its tab. No learner data goes to the viewer.
void openToothViewer() {
  final opened = web.window.open('/teeth/#study', '_blank');
  if (opened == null) web.window.location.assign('/teeth/');
}
