import 'dart:io';

import 'device_files.dart';

/// Small answers of the API in the app's storage. Without storage (e.g. in
/// tests), nothing is kept.
class LocalCache {
  static const _files = DeviceFiles('cache');

  String? read(String key) => _files.readSync(key);

  void write(String key, String value) {
    try {
      _files.writeSync(key, value);
    } on FileSystemException {
      // Full: it's asked for again next time.
    }
  }

  /// Forgets what was kept under [key].
  void remove(String key) {
    try {
      _files.removeSync(key);
    } on FileSystemException {
      // Nothing kept.
    }
  }

  /// Forgets everything this cache kept.
  void clear() {
    try {
      _files.clearSync();
    } on FileSystemException {
      // Nothing kept.
    }
  }
}
