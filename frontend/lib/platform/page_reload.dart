/// Reloads the page, on the web; not available elsewhere ([canReloadPage]).
library;

export 'page_reload_stub.dart' if (dart.library.js_interop) 'page_reload_web.dart';
