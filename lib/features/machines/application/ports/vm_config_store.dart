/// Port: access to a VM's `.conf` file — a `key="value"` store plus
/// raw load/save for full-text editing.
///
/// Presentation and application layers use this contract; the concrete
/// implementation lives in `infrastructure/storage/vm_config.dart`.
abstract class VmConfigStore {
  /// Reads one `key` value from [confPath], or null when absent.
  String? read(String confPath, String key);

  /// Reads several keys in a single file pass — callers needing more
  /// than one key pay one read+scan instead of one per key.
  Map<String, String?> readKeys(String confPath, Iterable<String> keys);

  /// Writes a `key="value"` entry to [confPath], replacing the
  /// existing line or appending a new one.
  void write(String confPath, String key, String value);

  /// Writes several `key="value"` entries in one pass — implementations
  /// should perform a single read-modify-write so batch updates pay the
  /// atomic commit cost once instead of per key.
  void writeAll(String confPath, Map<String, String> entries);

  /// Removes a `key="value"` entry entirely — distinct from writing an
  /// empty string, which keeps the key present (and non-default for
  /// keys where `""` is meaningful, e.g. it overrides a launcher's own
  /// default). No-op when the key is absent.
  void delete(String confPath, String key);

  /// Loads the full file contents (empty string when missing).
  Future<String> loadRaw(String confPath);

  /// Persists [content] as the new file contents.
  Future<void> saveRaw(String confPath, String content);
}
