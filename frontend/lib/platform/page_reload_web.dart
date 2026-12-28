import 'package:web/web.dart' as web;

import 'leave_guard.dart';

/// Loads the app anew, as the browser's reload button does, but without the
/// browser asking "Leave site?" ([LeaveGuard]): the player agreed already.
void reloadPage() {
  LeaveGuard.letGo();
  web.window.location.reload();
}
