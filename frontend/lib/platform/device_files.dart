import 'dart:io';

/// Texts kept in files of the app's own storage, one per key, in a folder of
/// their own. Uninstalling the app deletes them.
class DeviceFiles {
  const DeviceFiles(this.folder);

  /// The app's storage, set as the app starts. Without it, e.g. in tests,
  /// nothing is kept.
  static Directory? root;

  static int _writes = 0;

  final String folder;

  Directory? get _directory => switch (root) {
    final root? => Directory('${root.path}/$folder'),
    null => null,
  };

  static File _file(Directory directory, String key) =>
      File('${directory.path}/${Uri.encodeComponent(key)}');

  /// Written next to the file first, then moved over it: a file is never
  /// left half written.
  static File _draft(Directory directory) => File('${directory.path}/${_writes++}.tmp');

  String? readSync(String key) {
    final directory = _directory;
    if (directory == null) return null;
    try {
      return _file(directory, key).readAsStringSync();
    } on FileSystemException {
      return null; // Not kept.
    }
  }

  void writeSync(String key, String text) {
    final directory = _directory;
    if (directory == null) return;
    directory.createSync(recursive: true);
    (_draft(directory)..writeAsStringSync(text)).renameSync(_file(directory, key).path);
  }

  void removeSync(String key) {
    final directory = _directory;
    if (directory == null) return;
    final file = _file(directory, key);
    if (file.existsSync()) file.deleteSync();
  }

  void clearSync() {
    final directory = _directory;
    if (directory != null && directory.existsSync()) directory.deleteSync(recursive: true);
  }

  Future<String?> read(String key) async {
    final directory = _directory;
    if (directory == null) return null;
    try {
      return await _file(directory, key).readAsString();
    } on FileSystemException {
      return null; // Not kept.
    }
  }

  Future<void> write(String key, String text) async {
    final directory = _directory;
    if (directory == null) return;
    await directory.create(recursive: true);
    final draft = await _draft(directory).writeAsString(text);
    await draft.rename(_file(directory, key).path);
  }

  Future<void> clear() async {
    final directory = _directory;
    if (directory != null && await directory.exists()) await directory.delete(recursive: true);
  }
}
