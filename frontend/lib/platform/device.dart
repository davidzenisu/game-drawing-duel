/// Gets the device ready before the app runs: opens its storage and picks its
/// sound engine. Nothing to do on the web, where the browser has both.
library;

export 'device_app.dart' if (dart.library.js_interop) 'device_web.dart';
