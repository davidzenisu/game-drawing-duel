/// Nothing is kept outside the web: every visit asks the API again.
class LocalCache {
  String? read(String key) => null;

  void write(String key, String value) {}

  /// Forgets what was kept under [key].
  void remove(String key) {}

  /// Forgets everything this cache kept.
  void clear() {}
}
