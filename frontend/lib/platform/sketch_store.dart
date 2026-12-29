/// Keeps downloaded drawings on the device between visits: in the browser's
/// IndexedDB on the web, in the app's files elsewhere.
library;

export 'sketch_store_device.dart' if (dart.library.js_interop) 'sketch_store_web.dart';
