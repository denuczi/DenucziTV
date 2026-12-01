import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'package:denuczi_tv/core/network/network_client.dart';
import 'package:denuczi_tv/features/m3u/domain/m3u_drm.dart';
import 'package:denuczi_tv/features/m3u/domain/m3u_playlist.dart';
import 'package:denuczi_tv/features/player/application/clearkey_restream.dart';
import 'package:denuczi_tv/features/player/domain/dash_manifest.dart';

/// Manual media_kit diagnosis harness (not shipped).
///
/// Usage: flutter run -d linux -t tool/drm_player_probe.dart -- \
///   /absolute/path/to/playlist.m3u "Channel title"
///
/// Mounts a real Video widget first (so the platform VideoOutput — and its
/// EGL fallback — exists exactly like in the app), then opens one ClearKey
/// channel through the app restream pipeline, printing every player log and
/// error event. Exits after 15 seconds. Playlist files hold access
/// credentials: keep them outside the repository.
Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  final playlistPath =
      Platform.environment['PROBE_PLAYLIST'] ??
      (args.isNotEmpty ? args.first : '/tmp/denuczi_probe/dsports.m3u');
  final wanted =
      Platform.environment['PROBE_CHANNEL'] ??
      (args.length > 1 ? args[1] : 'DSports');
  final playlist = const M3uPlaylistParser().parse(
    File(playlistPath).readAsStringSync(),
  );
  final entry = playlist.entries.firstWhere(
    (candidate) => candidate.title == wanted,
    orElse: () => playlist.entries.first,
  );
  final stream = playlist.streamFor(entry.id)!;
  final drm = stream.drm!;
  debugPrint(
    'PROBE parsed ${entry.title} drm=${drm.type} keys=${drm.keys.length}',
  );

  runApp(
    MaterialApp(
      home: _ProbePage(stream: stream, drm: drm),
    ),
  );
}

class _ProbePage extends StatefulWidget {
  const _ProbePage({required this.stream, required this.drm});

  final M3uStream stream;
  final M3uDrm drm;

  @override
  State<_ProbePage> createState() => _ProbePageState();
}

class _ProbePageState extends State<_ProbePage> {
  final _network = NetworkClient();

  late final Player _player;
  late final VideoController _controller;
  ClearKeyRestream? _restream;
  StreamSubscription? _logs;
  StreamSubscription? _errors;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    final restream = ClearKeyRestream(
      onDiagnostic: (event) => debugPrint('PROBE RESTREAM $event'),
      manifestFetcher: DashManifestFetcher(_network.dio),
    );
    final playback = await restream.start(
      source: widget.stream.uri,
      headers: widget.stream.headers,
      keys: widget.drm.keys,
    );
    _restream = restream;
    debugPrint('PROBE relay=${playback.playbackUrl}');
    debugPrint(
      'PROBE qualities=${playback.qualities.map((q) => q.label).toList()} '
      'selected=${playback.selectedBandwidth}',
    );

    _player = Player();
    // media_kit 1.2.x hardcodes mpv defaults that break live restreams: a 5s
    // network timeout aborts while the decoder fetches its first fragment,
    // and cache-on-disk fails outright where no cache file can be written.
    final native = _player.platform as dynamic;
    await native.setProperty('network-timeout', '30');
    await native.setProperty('cache-on-disk', 'no');
    _controller = VideoController(_player);
    _logs = _player.stream.log.listen((log) {
      final prefix = log.prefix;
      if (prefix == 'stream' || prefix == 'file' || log.level == 'error') {
        debugPrint('PROBE [${log.prefix}/${log.level}] ${log.text}');
      }
    });
    _errors = _player.stream.error.listen((error) {
      debugPrint('PROBE STREAM.ERROR >>> $error');
    });
    _player.stream.playing.listen((playing) {
      debugPrint('PROBE playing=$playing');
    });
    _player.stream.buffering.listen((buffering) {
      debugPrint('PROBE buffering=$buffering');
    });
    if (!mounted) return;
    setState(() {});
    await _player.open(Media(playback.playbackUrl.toString()));
    debugPrint('PROBE open() returned');
    Timer(const Duration(seconds: 10), () async {
      debugPrint('PROBE --- summary ---');
      await _logs?.cancel();
      await _errors?.cancel();
      await _player.dispose();
      await _restream?.stop();
      _network.dispose();
      exit(0);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Center(
        child: SizedBox(
          width: 320,
          height: 180,
          child: _restream == null
              ? const ColoredBox(color: Colors.black12)
              : Video(controller: _controller),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _logs?.cancel();
    _errors?.cancel();
    _player.dispose();
    _restream?.stop();
    _network.dispose();
    super.dispose();
  }
}
