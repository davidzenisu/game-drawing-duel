/// Whether [pickTextFile] works here: only on the web.
const canPickFile = false;

/// Not available outside the web.
Future<String?> pickTextFile({required String accept}) =>
    throw UnsupportedError('Picking files only works in the browser.');
