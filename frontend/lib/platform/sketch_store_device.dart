import 'device_files.dart';

/// Drawings in the app's storage, by character id. A character's drawing
/// never changes, so nothing ever goes stale. Without storage (e.g. in
/// tests), nothing is kept.
class SketchStore {
  static const _files = DeviceFiles('sketches');

  /// The drawing of character [id] as the API sent it, or null.
  Future<String?> read(String id) => _files.read(id);

  Future<void> write(String id, String json) => _files.write(id, json);

  Future<void> clear() => _files.clear();
}
