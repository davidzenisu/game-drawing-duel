/// Small answers of the API kept on the device between visits: in the
/// browser's local storage on the web, in the app's files elsewhere.
library;

export 'local_cache_device.dart' if (dart.library.js_interop) 'local_cache_web.dart';
