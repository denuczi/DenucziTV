import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';

import '../../../core/errors/app_exception.dart';
import '../domain/dash_manifest.dart';
import '../domain/ffmpeg_runtime.dart';
import '../domain/restream_relay_server.dart';

/// The result of starting a restream: the loopback URL the player must open,
/// the video renditions the provider offers, and the rendition actually in
/// use (the one nearest to the requested bandwidth).
final class RestreamPlayback {
  const RestreamPlayback({
    required this.playbackUrl,
    required this.qualities,
    required this.selectedBandwidth,
  });

  final Uri playbackUrl;
  final List<DashQuality> qualities;
  final int? selectedBandwidth;
}

/// A manifest source with its credentials, kept for live manifest reloads.
final class RestreamSource {
  const RestreamSource({required this.url, required this.headers});

  final Uri url;
  final Map<String, String> headers;
}

/// Builds the ffmpeg command line that decrypts a ClearKey DASH source and
/// emits a continuous MPEG-TS on stdout. Pure so it can be tested directly.
final class RestreamArgs {
  const RestreamArgs._();

  static List<String> build({
    required Uri source,
    required Map<String, String> headers,
    required Map<String, String> keys,
    required bool multiKey,
  }) {
    assert(keys.isNotEmpty, 'A restream needs at least one key.');
    return [
      '-hide_banner',
      '-loglevel',
      'warning',
      '-headers',
      _headerBlock(headers),
      if (multiKey) ..._multiKeyOption(keys) else ..._singleKeyOption(keys),
      '-i',
      source.toString(),
      '-c',
      'copy',
      '-f',
      'mpegts',
      'pipe:1',
    ];
  }

  // ffmpeg expects every header to end with CRLF, including the last one.
  static String _headerBlock(Map<String, String> headers) =>
      headers.entries.map((entry) => '${entry.key}: ${entry.value}\r\n').join();

  /// Stable releases only take a default key; the stream is then assumed to
  /// use it for every encrypted track.
  static List<String> _singleKeyOption(Map<String, String> keys) => [
    '-cenc_decryption_key',
    keys.values.first,
  ];

  /// KID-mapped builds take `cenc_decryption_keys=kid=key,...`; entries
  /// without a resolvable KID cannot be mapped and are left out.
  static List<String> _multiKeyOption(Map<String, String> keys) => [
    '-cenc_decryption_keys',
    [
      for (final entry in keys.entries)
        if (entry.key.isNotEmpty) '${entry.key}=${entry.value}',
    ].join(','),
  ];
}

/// The minimal process surface the restream controller needs. Abstracted so
/// the kill-with-timeout supervision can be tested without spawning ffmpeg.
abstract interface class RestreamProcess {
  Stream<List<int>> get stdout;

  Stream<String> get stderr;

  Future<int> get exitCode;

  /// Requests termination. Returns whether the signal was delivered.
  bool kill();

  /// Escalates after the grace period. On Windows this terminates too.
  bool killHard();
}

final class IoRestreamProcess implements RestreamProcess {
  IoRestreamProcess._(this._process);

  final Process _process;

  static Future<RestreamProcess> start(String executable, List<String> args) =>
      Process.start(executable, args).then(IoRestreamProcess._);

  @override
  Stream<List<int>> get stdout => _process.stdout;

  @override
  Stream<String> get stderr => _process.stderr.transform(utf8.decoder);

  @override
  Future<int> get exitCode => _process.exitCode;

  @override
  bool kill() => _process.kill();

  @override
  bool killHard() {
    // Windows has no distinct signals: kill() terminates the process tree
    // entry, which is the escalation itself.
    if (Platform.isWindows) return _process.kill();
    return _process.kill(ProcessSignal.sigkill);
  }
}

/// Owns one decrypting ffmpeg restream: it spawns the process, relays the
/// resulting MPEG-TS on an authenticated loopback URL, and guarantees the
/// process is gone — with a grace timeout before the hard kill — when the
/// channel changes or the player closes. Live DASH sources fail transiently
/// (a bad manifest window kills the decoder), so the supervisor respawns
/// ffmpeg while keeping the same relay URL instead of failing the playback.
final class ClearKeyRestream {
  ClearKeyRestream({
    FfmpegLocator? locator,
    this.killTimeout = const Duration(seconds: 2),
    this.maxDiagnostics = 40,
    this.maxRespawns = 5,
    this.respawnBackoff = const Duration(milliseconds: 500),
    this.stableAfter = const Duration(seconds: 5),
    this.onDiagnostic,
    Future<RestreamProcess> Function(String executable, List<String> args)?
    startProcess,
    Future<FfmpegCapabilities> Function(String executable)? loadCapabilities,
    ManifestFetcher? manifestFetcher,
  }) : _locator = locator ?? FfmpegLocator(),
       _startProcess = startProcess ?? IoRestreamProcess.start,
       _loadCapabilities = loadCapabilities ?? FfmpegCapabilities.load,
       _manifestFetcher = manifestFetcher ?? DashManifestFetcher(Dio());

  final FfmpegLocator _locator;
  final Duration killTimeout;
  final int maxDiagnostics;
  final int maxRespawns;
  final Duration respawnBackoff;
  final Duration stableAfter;
  final void Function(String event)? onDiagnostic;
  final ManifestFetcher _manifestFetcher;

  final Future<RestreamProcess> Function(String executable, List<String> args)
  _startProcess;
  final Future<FfmpegCapabilities> Function(String executable)
  _loadCapabilities;

  String? _executable;
  List<String>? _args;
  RestreamProcess? _process;
  StreamSubscription<String>? _stderr;
  RestreamRelayServer? _relay;
  bool _multiKeyCapable = false;
  bool _stopping = false;
  int _respawnCount = 0;
  Timer? _respawnTimer;
  Timer? _stabilityTimer;
  RestreamSource? _source;
  int? _targetBandwidth;
  List<DashQuality> _qualities = const [];

  List<DashQuality> get qualities => List.unmodifiable(_qualities);

  /// The last stderr lines of the failed run, for diagnostics. Never shows
  /// provider URLs to users; the UI only reports them as a generic failure.
  List<String> get diagnostics => List.unmodifiable(_diagnostics);
  final List<String> _diagnostics = [];

  /// Starts the restream and returns what the player needs to open it.
  ///
  /// [targetBandwidth] selects the rendition closest to that value; `null`
  /// picks the highest one the provider offers.
  Future<RestreamPlayback> start({
    required Uri source,
    required Map<String, String> headers,
    required Map<String, String> keys,
    int? targetBandwidth,
  }) async {
    await stop();
    _stopping = false;
    _source = RestreamSource(url: source, headers: headers);
    _targetBandwidth = targetBandwidth;
    final executable = _locator.locate();
    if (!_multiKeyCapable) {
      _multiKeyCapable = (await _loadCapabilities(executable))
          .supportsMultipleKeys;
    }
    _executable = executable;

    // Fetch the manifest once up front: it validates the channel, builds the
    // quality list for the player UI, and primes the first demuxer load.
    try {
      final manifest = await _manifestFetcher.fetch(source, headers);
      _qualities = DashManifestFilter.videoQualities(manifest.text);
      _pendingManifest = manifest;
    } on AppException {
      await stop();
      rethrow;
    }

    final relay = RestreamRelayServer(
      onDiagnostic: onDiagnostic,
      manifestProvider: _serveManifest,
    );
    await relay.start();
    _relay = relay;
    final manifestUrl = relay.manifestUrl;
    if (manifestUrl == null) {
      await stop();
      throw const AppException('The media decoder could not start.');
    }
    _args = RestreamArgs.build(
      source: manifestUrl,
      headers: headers,
      keys: keys,
      multiKey: _multiKeyCapable && keys.length > 1,
    );
    try {
      await _spawn();
    } on AppException {
      await stop();
      rethrow;
    } catch (_) {
      await stop();
      throw const AppException('The media decoder could not start.');
    }
    final selected =
        _targetBandwidth ??
        (_qualities.isNotEmpty ? _qualities.first.bandwidth : null);
    return RestreamPlayback(
      playbackUrl: relay.url,
      qualities: qualities,
      selectedBandwidth: selected,
    );
  }

  /// Refetches the provider manifest (live manifests rotate signed URLs and
  /// publish times) and rewrites it for the selected rendition. The manifest
  /// primed by [start] is served once before the first provider reload.
  Future<List<int>> _serveManifest() async {
    final source = _source;
    if (source == null) {
      throw const AppException('The restream is not started.');
    }
    final primed = _pendingManifest;
    if (primed != null) {
      _pendingManifest = null;
      return utf8.encode(
        DashManifestFilter.apply(
          primed.text,
          base: primed.url,
          bandwidth: _targetBandwidth,
        ),
      );
    }
    final manifest = await _manifestFetcher.fetch(source.url, source.headers);
    final rewritten = DashManifestFilter.apply(
      manifest.text,
      base: manifest.url,
      bandwidth: _targetBandwidth,
    );
    return utf8.encode(rewritten);
  }

  DashManifest? _pendingManifest;

  /// Terminates the restream and its supervision. Killing is graceful first
  /// and hard after [killTimeout]; it never leaves the process behind.
  Future<void> stop() async {
    _stopping = true;
    _respawnTimer?.cancel();
    _respawnTimer = null;
    _stabilityTimer?.cancel();
    _stabilityTimer = null;
    _respawnCount = 0;
    final process = _process;
    _process = null;
    final relay = _relay;
    _relay = null;
    if (process != null) {
      var delivered = false;
      try {
        delivered = process.kill();
      } catch (_) {
        // An already-dead process may reject the signal; its exit code still
        // completes below.
      }
      if (delivered) {
        try {
          await process.exitCode.timeout(killTimeout);
        } on TimeoutException {
          process.killHard();
          await process.exitCode;
        }
      } else {
        await process.exitCode;
      }
    }
    await _stderr?.cancel();
    _stderr = null;
    await relay?.stop();
  }

  Future<void> _spawn() async {
    final relay = _relay;
    final executable = _executable;
    final args = _args;
    if (relay == null || executable == null || args == null) {
      throw StateError('The restream is not started.');
    }
    final process = await _startProcess(executable, args);
    _process = process;
    await _stderr?.cancel();
    _diagnostics.clear();
    _stderr = process.stderr.listen(
      (line) {
        _recordDiagnostic(line);
        for (final entry in line.split('\n')) {
          if (entry.trim().isNotEmpty) {
            onDiagnostic?.call('ffmpeg: ${entry.trim()}');
          }
        }
      },
      onError: (Object _) {},
      cancelOnError: true,
    );
    unawaited(process.exitCode.then((code) => _onProcessExit(process, code)));
    await relay.attach(process.stdout);
    _stabilityTimer?.cancel();
    _stabilityTimer = Timer(stableAfter, () => _respawnCount = 0);
  }

  Future<void> _onProcessExit(RestreamProcess process, int code) async {
    onDiagnostic?.call('ffmpeg exited code=$code');
    if (_stopping || !identical(_process, process)) return;
    await _stderr?.cancel();
    _stderr = null;
    if (_respawnCount >= maxRespawns) {
      // Give up: close the relay so a waiting player sees a definite failure
      // instead of a silent socket, and the player retry flow takes over.
      onDiagnostic?.call('respawn budget exhausted');
      await stop();
      return;
    }
    _respawnCount++;
    final delay = respawnBackoff * (1 << (_respawnCount - 1).clamp(0, 2));
    onDiagnostic?.call('respawning in ${delay.inMilliseconds}ms');
    _respawnTimer = Timer(delay, () {
      if (_stopping) return;
      unawaited(
        _spawn().catchError((Object error) {
          onDiagnostic?.call('respawn failed: $error');
          return stop();
        }),
      );
    });
  }

  void _recordDiagnostic(String line) {
    for (final entry in line.split('\n')) {
      final trimmed = entry.trim();
      if (trimmed.isEmpty) continue;
      _diagnostics.add(trimmed);
      while (_diagnostics.length > maxDiagnostics) {
        _diagnostics.removeAt(0);
      }
    }
  }
}
