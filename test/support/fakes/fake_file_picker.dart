import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:cross_file/cross_file.dart';
import 'package:file_picker_platform_interface/file_picker_platform_interface.dart';
import 'package:path/path.dart' as p;
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

/// A picked file backed by a real path on disk — mirrors the
/// LinuxPlatformFile shape the shipped backend returns.
final class FakePlatformFile extends PlatformFile {
  FakePlatformFile(String path) : uri = Uri.file(path), _file = File(path);

  @override
  final Uri uri;

  final File _file;

  @override
  String get name => p.basename(_file.path);

  @override
  XFile get xFile => XFile(_file.path, name: name);

  @override
  int? lengthSync() => _file.existsSync() ? _file.lengthSync() : null;

  @override
  Future<int> length() => _file.length();

  @override
  Future<Uint8List> readAsBytes() => _file.readAsBytes();

  @override
  Stream<Uint8List> readAsByteStream() =>
      _file.openRead().map(Uint8List.fromList);
}

/// Test double for `FilePickerPlatform.instance` — file_picker 12 has no
/// injectable seam of its own, but the platform interface instance is
/// swappable. The real Linux backend talks to the xdg-desktop-portal over
/// D-Bus, which never resolves inside a widget test.
///
/// Defaults model "user cancelled" (empty picks, null URI) — the same
/// outcome a hung picker produced, so installing this unconditionally is
/// behaviour-preserving while removing a real-D-Bus dependency.
class FakeFilePicker extends FilePickerPlatform
    with MockPlatformInterfaceMixin {
  /// Files returned by pickFiles/pickFile/pickFileAndDirectoryPaths.
  List<PlatformFile> files = const [];

  /// Directory returned by getDirectoryPath.
  String? directoryPath;

  /// When set, getDirectoryPath awaits this gate before answering —
  /// models a native picker still open while the widget unmounts.
  Completer<String?>? directoryGate;

  /// URI returned by saveFile. When it uses the `file` scheme the bytes
  /// are actually written, matching the plugin's write-itself contract.
  Uri? savedUri;

  /// When false, saveFile returns [savedUri] without writing the bytes —
  /// lets a capture pre-seed an existing target with different content
  /// so the caller's overwrite-confirmation branch fires.
  bool writeSavedFile = true;

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    void Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async => files.isEmpty ? null : files.first;

  @override
  Future<List<PlatformFile>> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    void Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async => files;

  @override
  Future<List<String>> pickFileAndDirectoryPaths({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
  }) async => [
    for (final f in files)
      if (f.path != null) f.path!,
  ];

  @override
  Future<String?> getDirectoryPath({
    String? dialogTitle,
    String? initialDirectory,
    AndroidOptions androidOptions = const AndroidOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) => directoryGate?.future ?? Future.value(directoryPath);

  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    String? dialogTitle,
    String? initialDirectory,
    void Function(FilePickerStatus)? onFileSaving,
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    final uri = savedUri;
    if (uri != null && uri.scheme == 'file' && writeSavedFile) {
      await File.fromUri(uri).writeAsBytes(bytes);
    }
    return uri;
  }

  @override
  Future<void> clearTemporaryFiles() async {}

  @override
  Future<void> skipEntitlementsChecks() async {}
}
