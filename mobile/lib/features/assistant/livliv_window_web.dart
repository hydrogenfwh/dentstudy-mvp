import 'package:web/web.dart' as web;
import '../../app/shared.dart' show store;

// Open directly from the tap. Browsers that block new tabs can use the same tab.
void openLivLivConversation() {
  if (!store.xiaochiEnabled) return;
  // No account identifiers or credentials in the URL.
  final source = store.userId == 'guest' ? 'study-guest' : 'study';
  final url = '/livliv/conversation.html#$source';
  final opened = web.window.open(url, '_blank');
  if (opened == null) web.window.location.assign(url);
}
