import 'dart:io';

import '../../../core/errors/app_exception.dart';

/// Locates the ffmpeg executable that decrypts DRM streams. An explicitly
/// configured runtime takes precedence, then the binary shipped with the
/// application. On Linux the system PATH is a fallback so users of distribution
/// builds can rely on their own ffmpeg.
final class FfmpegLocator {
  FfmpegLocator({
    Map<String, String>? environment,
    this._executableDirectory,
    bool Function(String path)? exists,
  }) : _environment = environment ?? Platform.environment,
       _exists = exists ?? _defaultExists;

  static const _windowsExecutable = 'ffmpeg.exe';
  static const _overrideVariable = 'DENUCZI_FFMPEG';

  final Map<String, String> _environment;
  final String? _executableDirectory;
  final bool Function(String path) _exists;

  /// Returns a usable executable path or throws an [AppException].
  String locate() {
    final configured = _configuredPath();
    if (configured != null) {
      if (_exists(configured)) return configured;
      throw const AppException(
        'The configured media decoder runtime was not found.',
      );
    }
    final bundled = _bundledPath();
    if (bundled != null && _exists(bundled)) return bundled;
    final onPath = _pathSearch();
    if (onPath != null) return onPath;
    throw const AppException('The media decoder runtime is missing.');
  }

  /// Returns an explicitly configured executable, if any. This lets users of
  /// read-only packages (such as MSIX) point at a compatible runtime with its
  /// own shared libraries.
  String? _configuredPath() {
    final configured = _environment[_overrideVariable]?.trim();
    return configured == null || configured.isEmpty ? null : configured;
  }

  String? _bundledPath() {
    final directory =
        _executableDirectory ?? _parentOf(Platform.resolvedExecutable);
    if (directory == null || directory.isEmpty) return null;
    return '$directory${Platform.pathSeparator}${_binaryName()}';
  }

  String? _pathSearch() {
    final path = _environment['PATH'];
    if (path == null || path.isEmpty) return null;
    // The PATH environment list separator differs from the path separator.
    final entrySeparator = Platform.isWindows ? ';' : ':';
    for (final directory in path.split(entrySeparator)) {
      if (directory.isEmpty) continue;
      final candidate = '$directory${Platform.pathSeparator}${_binaryName()}';
      if (_exists(candidate)) return candidate;
    }
    return null;
  }

  static String _binaryName() =>
      Platform.isWindows ? _windowsExecutable : 'ffmpeg';

  static String? _parentOf(String executable) {
    final separator = executable.lastIndexOf(Platform.pathSeparator);
    return separator <= 0 ? null : executable.substring(0, separator);
  }

  static bool _defaultExists(String path) {
    try {
      return File(path).existsSync();
    } catch (_) {
      return false;
    }
  }
}

/// Features of the located ffmpeg build that vary between distributions.
///
/// Stable FFmpeg releases (7.1 through 9.x at the time of writing) only
/// accept a single `cenc_decryption_key`; the KID-mapped `cenc_decryption_keys`
/// option exists on patched builds. Probing keeps both working.
final class FfmpegCapabilities {
  const FfmpegCapabilities({required this.supportsMultipleKeys});

  final bool supportsMultipleKeys;

  static Future<FfmpegCapabilities> load(String executable) async {
    try {
      final result = await Process.run(executable, const [
        '-hide_banner',
        '-h',
        'demuxer=dash',
      ]);
      return FfmpegCapabilities(
        supportsMultipleKeys: '${result.stdout}'.contains(
          'cenc_decryption_keys',
        ),
      );
    } on ProcessException {
      throw const AppException('The media decoder runtime is missing.');
    }
  }
}
