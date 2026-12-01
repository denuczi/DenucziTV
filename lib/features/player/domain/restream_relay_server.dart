import 'dart:async';
import 'dart:io';
import 'dart:math';

/// Serves a live MPEG-TS byte stream on loopback, authenticated by a
/// per-session token so unrelated local processes cannot consume it.
///
/// The upstream is drained continuously even without a client: backpressure
/// from a stalled consumer must never fill the ffmpeg stdout pipe and stall
/// the restream. Bytes produced before the first client connects are buffered
/// (bounded) so playback never misses the initial PAT/PMT packets.
final class RestreamRelayServer {
  RestreamRelayServer({
    Random? random,
    this.onDiagnostic,
    this.manifestProvider,
  }) : _random = random ?? Random.secure() {
    _token = _generateToken();
  }

  static const _maxStartupBufferBytes = 512 * 1024;
  static const _tokenBytes = 16;

  /// Optional diagnostics hook for manual verification. Never used in the
  /// production player; events carry no media content.
  final void Function(String event)? onDiagnostic;

  /// Builds the DASH manifest served at `<token>/manifest.mpd`, called once
  /// per request so live manifests refresh from the provider. When absent,
  /// the manifest endpoint answers 404.
  final Future<List<int>> Function()? manifestProvider;

  final Random _random;
  late final String _token;

  HttpServer? _server;
  StreamSubscription<List<int>>? _upstream;
  HttpResponse? _client;
  final List<List<int>> _startupBuffer = [];
  int _startupBytes = 0;
  bool _upstreamDone = false;

  Uri? _url;

  /// The loopback playback URL, including the session token. Valid once
  /// [start] has completed.
  Uri get url => _url!;

  /// The loopback manifest URL, or `null` when no [manifestProvider] is set.
  Uri? get manifestUrl {
    final server = _server;
    if (server == null || manifestProvider == null) return null;
    return Uri(
      scheme: 'http',
      host: '127.0.0.1',
      port: server.port,
      path: '/$_token/manifest.mpd',
    );
  }

  Future<void> start([Stream<List<int>>? upstream]) async {
    if (_server != null) {
      throw StateError('The relay server is already running.');
    }
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server = server;
    _url = Uri(
      scheme: 'http',
      host: '127.0.0.1',
      port: server.port,
      path: '/$_token/stream.ts',
    );
    server.listen(_onRequest, onError: (Object _) {});
    if (upstream != null) {
      await attach(upstream);
    }
  }

  /// Replaces the upstream source, keeping the same server and URL. Used by
  /// the restream supervisor to respawn a failed decoder without invalidating
  /// the playback URL the player already knows.
  Future<void> attach(Stream<List<int>> upstream) async {
    await _upstream?.cancel();
    _upstreamDone = false;
    _startupBuffer.clear();
    _startupBytes = 0;
    _upstream = upstream.listen(
      _forward,
      onDone: _finishUpstream,
      onError: (Object _) => _finishUpstream(),
    );
  }

  /// Stops accepting connections and detaches from the upstream. The
  /// upstream stream itself is left to the owner.
  Future<void> stop() async {
    final server = _server;
    _server = null;
    _url = null;
    _closeClient();
    await _upstream?.cancel();
    _upstream = null;
    _startupBuffer.clear();
    _startupBytes = 0;
    _upstreamDone = false;
    await server?.close(force: true);
  }

  /// Serves a freshly generated manifest: live manifests refresh from the
  /// provider on every demuxer reload, so the provider is queried per GET.
  Future<void> _serveManifest(HttpRequest request) async {
    final provider = manifestProvider;
    if (request.method != 'GET' || provider == null) {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }
    try {
      final bytes = await provider();
      request.response.headers.contentType = ContentType(
        'application',
        'dash+xml',
      );
      request.response.add(bytes);
      await request.response.close();
    } catch (_) {
      request.response.statusCode = HttpStatus.badGateway;
      await request.response.close();
    }
  }

  void _forward(List<int> chunk) {
    final client = _client;
    if (client == null) {
      // Buffer the stream head for the first consumer; afterwards the bytes
      // a disconnected consumer misses are gone, which is correct for live.
      if (_startupBytes < _maxStartupBufferBytes) {
        _startupBuffer.add(chunk);
        _startupBytes += chunk.length;
      }
      return;
    }
    try {
      client.add(chunk);
    } catch (_) {
      onDiagnostic?.call('write failed, detaching consumer');
      _closeClient();
    }
  }

  Future<void> _onRequest(HttpRequest request) async {
    onDiagnostic?.call(
      'client ${request.connectionInfo?.remotePort} ${request.method} '
      '${request.uri.path}',
    );
    final path = request.uri.path;
    if (path == '/$_token/manifest.mpd') {
      await _serveManifest(request);
      return;
    }
    if (request.method != 'GET' || path != '/$_token/stream.ts') {
      // Unknown or unauthorized consumers get no stream data.
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }
    final response = request.response
      ..statusCode = HttpStatus.ok
      ..headers.contentType = ContentType('video', 'mp2t');
    // Newest consumer wins: a reconnecting player must not fight a dead one.
    _closeClient();
    _client = response;
    for (final chunk in _startupBuffer) {
      response.add(chunk);
    }
    _startupBuffer.clear();
    _startupBytes = 0;
    if (_upstreamDone) {
      // The decoder finished before the player connected: end the response
      // so the consumer sees a finished stream instead of hanging.
      await response.close();
      return;
    }
    unawaited(
      response.done.then(
        (_) => _detachClient(response),
        onError: (Object _) {
          _detachClient(response);
        },
      ),
    );
  }

  void _finishUpstream() {
    onDiagnostic?.call('upstream closed');
    _upstreamDone = true;
    _closeClient();
  }

  void _closeClient() {
    final client = _client;
    _client = null;
    if (client != null) {
      unawaited(client.close().catchError((Object _) {}));
    }
  }

  void _detachClient(HttpResponse response) {
    if (identical(_client, response)) {
      _client = null;
    }
  }

  String _generateToken() {
    return List.generate(
      _tokenBytes,
      (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }
}
