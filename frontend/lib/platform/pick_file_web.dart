import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// Whether [pickTextFile] works here: on the web, it does.
const canPickFile = true;

/// Opens the browser's file picker for the file types in [accept] (e.g.
/// `.csv,text/csv`) and reads the picked file as UTF-8 text; null if none
/// was picked.
Future<String?> pickTextFile({required String accept}) {
  final picked = Completer<String?>();
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = accept
    ..style.display = 'none';
  void done(String? text) {
    if (!picked.isCompleted) picked.complete(text);
    input.remove();
  }

  Future<void> read(web.File file) async {
    try {
      done((await file.text().toDart).toDart);
    } catch (error, stack) {
      if (!picked.isCompleted) picked.completeError(error, stack);
      input.remove();
    }
  }

  input.addEventListener(
    'change',
    ((web.Event _) {
      final file = input.files?.item(0);
      file == null ? done(null) : read(file);
    }).toJS,
  );
  input.addEventListener('cancel', ((web.Event _) => done(null)).toJS);
  web.document.body!.append(input);
  input.click();
  return picked.future;
}
