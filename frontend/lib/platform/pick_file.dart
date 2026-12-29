/// Lets the player pick a CSV file, e.g. of prompts, through the browser's
/// file picker on the web, through the phone's elsewhere.
library;

export 'pick_file_device.dart' if (dart.library.js_interop) 'pick_file_web.dart';
