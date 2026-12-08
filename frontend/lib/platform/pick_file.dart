/// Lets the player pick a text file, e.g. a CSV file of prompts, through
/// the browser's file picker on the web; not available elsewhere
/// ([canPickFile]).
library;

export 'pick_file_stub.dart' if (dart.library.js_interop) 'pick_file_web.dart';
