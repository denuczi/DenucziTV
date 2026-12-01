import 'dart:async';
import 'dart:io';

import 'package:denuczi_tv/features/m3u/domain/m3u_playlist.dart';
import 'package:dio/dio.dart';

import 'package:denuczi_tv/features/player/application/clearkey_restream.dart';
import 'package:denuczi_tv/features/player/domain/dash_manifest.dart';

/// Manual verification harness for ClearKey playback.
///
/// Usage: `dart run tool/probe_drm.dart <playlist-file> <channel-title>`
///
/// The playlist file must contain one `#KODIPROP` ClearKey entry. The harness
/// plays it through the app's restream pipeline and captures ~10 seconds of
/// the decrypted MPEG-TS to verify the output (e.g. with ffprobe).
///
/// Playlist files hold access credentials: keep them outside the repository.
Future<void> main(List<String> args) async {
  if (args.length < 2) {
    // ignore: avoid_print
    print(
      'Usage: dart run tool/probe_drm.dart <playlist-file> <channel-title>',
    );
    exitCode = 64;
    return;
  }
  final text = File(args[0]).readAsStringSync();
  final parsed = const M3uPlaylistParser().parse(text);
  final entry = parsed.entries.firstWhere(
    (candidate) => candidate.title == args[1],
    orElse: () => parsed.entries.first,
  );
  final stream = parsed.streamFor(entry.id)!;
  final drm = stream.drm;
  // ignore: avoid_print
  print(
    'PARSED title=${entry.title} drm=$drm keys=${drm?.keys.length ?? 0} '
    'headers=${stream.headers.keys.toList()}',
  );
  if (drm == null || !drm.isSupported) {
    // ignore: avoid_print
    print('UNSUPPORTED: the entry must be a ClearKey channel.');
    exitCode = 65;
    return;
  }

  final restream = ClearKeyRestream(
    manifestFetcher: DashManifestFetcher(Dio()),
  );
  var url = Uri();
  try {
    final playback = await restream.start(
      source: stream.uri,
      headers: stream.headers.isEmpty
          ? const {'User-Agent': 'DenucziTV-probe'}
          : stream.headers,
      keys: drm.keys,
    );
    url = playback.playbackUrl;
    // ignore: avoid_print
    print(
      'QUALITIES ${playback.qualities.map((q) => q.label).toList()} '
      'selected=${playback.selectedBandwidth}',
    );
    // ignore: avoid_print
    print('RELAY $url');

    final client = HttpClient();
    final response = await (await client.getUrl(url)).close();
    // ignore: avoid_print
    print(
      'HTTP status=${response.statusCode} '
      'ct=${response.headers.value('content-type')}',
    );

    final sink = File('/tmp/denuczi_probe_relay.ts').openWrite();
    var bytes = 0;
    final subscription = response.listen((chunk) {
      bytes += chunk.length;
      sink.add(chunk);
    });
    await Future<void>.delayed(const Duration(seconds: 10));
    await subscription.cancel();
    await sink.flush();
    await sink.close();
    // ignore: avoid_print
    print('CAPTURED $bytes bytes in 10s');
    client.close(force: true);
  } finally {
    await restream.stop();
    // ignore: avoid_print
    print('STOPPED cleanly');
  }
}
