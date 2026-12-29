/// Hands the player a file the app made, e.g. a drawing as PNG: through the
/// browser's downloads on the web, through the share sheet elsewhere
/// ([sharesFiles]).
library;

export 'download_device.dart' if (dart.library.js_interop) 'download_web.dart';
