import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:denuczi_tv/core/errors/app_exception.dart';
import 'package:denuczi_tv/features/player/application/clearkey_restream.dart';
import 'package:denuczi_tv/features/player/domain/dash_manifest.dart';
import 'package:denuczi_tv/features/player/domain/ffmpeg_runtime.dart';

final class FakeRestreamProcess implements RestreamProcess {
  FakeRestreamProcess({Completer<int>? exitCode})
    : _exit = exitCode ?? Completer<int>();

  final Completer<int> _exit;
  final StreamController<String> stderrController = StreamController<String>();

  int kills = 0;
  int hardKills = 0;

  /// Whether the graceful signal ends the process, as SIGTERM does for
  /// ffmpeg. Set to false to simulate a hung decoder.
  bool exitsOnKill = true;

  void exit(int code) {
    if (!_exit.isCompleted) _exit.complete(code);
  }

  @override
  Stream<List<int>> get stdout => const Stream.empty();

  @override
  Stream<String> get stderr => stderrController.stream;

  @override
  Future<int> get exitCode => _exit.future;

  @override
  bool kill() {
    kills++;
    if (exitsOnKill) exit(0);
    return true;
  }

  @override
  bool killHard() {
    hardKills++;
    exit(137);
    return true;
  }
}

const syntheticManifest = '''
<MPD xmlns="urn:mpeg:dash:schema:mpd:2011" type="dynamic">
  <Period>
    <AdaptationSet contentType="audio" mimeType="audio/mp4">
      <Representation id="audio1" bandwidth="128000" codecs="mp4a.40.2"/>
    </AdaptationSet>
    <AdaptationSet contentType="video" mimeType="video/mp4">
      <ContentProtection schemeIdUri="urn:mpeg:dash:mp4protection:2011" value="cenc" cenc:default_KID="71133ea8-e194-1323-a21a-cb5090c5c469"/>
      <SegmentTemplate initialization="init-\$RepresentationID\$.mp4" media="seg-\$RepresentationID\$-\$Time\$.mp4"/>
      <Representation id="v240" bandwidth="400000" width="416" height="240"/>
      <Representation id="v720" bandwidth="1500000" width="1280" height="720"/>
      <Representation id="v1080" bandwidth="3000000" width="1920" height="1080"/>
    </AdaptationSet>
  </Period>
</MPD>
''';

final class FakeManifestFetcher implements ManifestFetcher {
  int fetches = 0;

  @override
  Future<DashManifest> fetch(Uri url, Map<String, String> headers) async {
    fetches++;
    return DashManifest(
      bytes: utf8.encode(syntheticManifest),
      url: finalManifestUrl,
    );
  }
}

final finalManifestUrl = Uri.parse('https://cdn.example.net/signed/live.mpd');

void main() {
  // Keep the fixture portable between Linux and Windows CI runners.
  final executableDirectory = Platform.isWindows
      ? r'C:\denuczi\bin'
      : '/opt/denuczi/bin';

  final executableName = Platform.isWindows ? 'ffmpeg.exe' : 'ffmpeg';

  final executable =
      '$executableDirectory${Platform.pathSeparator}$executableName';

  final source = Uri.parse('https://media.example.org/live.mpd');

  late FakeRestreamProcess process;
  late List<List<String>> startedCommands;

  ClearKeyRestream controller({
    Duration killTimeout = const Duration(milliseconds: 100),
    int maxDiagnostics = 40,
    bool multiKey = false,
    ManifestFetcher? manifest,
  }) => ClearKeyRestream(
    locator: FfmpegLocator(
      environment: {'PATH': executableDirectory},
      exists: (path) => path == executable,
    ),
    killTimeout: killTimeout,
    maxDiagnostics: maxDiagnostics,
    startProcess: (exe, args) async {
      expect(exe, executable);
      startedCommands.add(args);
      return process;
    },
    loadCapabilities: (_) async =>
        FfmpegCapabilities(supportsMultipleKeys: multiKey),
    manifestFetcher: manifest ?? FakeManifestFetcher(),
  );

  setUp(() {
    process = FakeRestreamProcess();
    startedCommands = [];
  });

  group('ClearKeyRestream.start', () {
    test('spawns ffmpeg and returns a tokenized loopback URL', () async {
      final restream = controller();

      final playback = await restream.start(
        source: source,
        headers: const {'User-Agent': 'Agent'},
        keys: const {'kid': 'key'},
      );

      expect(startedCommands, hasLength(1));

      expect(
        startedCommands.single,
        containsAllInOrder([
          '-cenc_decryption_key',
          'key',
          '-i',
          // The demuxer reads the relay manifest, not the provider URL.
          playback.playbackUrl.toString().replaceFirst(
            'stream.ts',
            'manifest.mpd',
          ),
        ]),
      );

      final parsed = Uri.parse(playback.playbackUrl.toString());

      expect(parsed.host, '127.0.0.1');
      expect(parsed.pathSegments, hasLength(2));
      expect(parsed.pathSegments.last, 'stream.ts');

      // The player opens the relay manifest, not the provider URL.
      expect(
        Uri.parse(
          startedCommands.single[startedCommands.single.indexOf('-i') + 1],
        ).path,
        endsWith('manifest.mpd'),
      );

      expect(playback.qualities.map((q) => q.id), ['v1080', 'v720', 'v240']);
      expect(playback.selectedBandwidth, 3000000);

      await restream.stop();

      expect(process.kills, 1);
      expect(process.hardKills, 0);
    });

    test(
      'escalates to a hard kill when ffmpeg ignores the graceful one',
      () async {
        // The fake keeps running past the graceful signal; only killHard()
        // ends it, exactly like a hung decoder under SIGTERM.
        process.exitsOnKill = false;

        final restream = controller(
          killTimeout: const Duration(milliseconds: 20),
        );

        await restream.start(
          source: source,
          headers: const {},
          keys: const {'kid': 'key'},
        );

        await restream.stop();

        expect(process.kills, 1);
        expect(process.hardKills, 1);
      },
    );

    test(
      'does not escalate when ffmpeg exits within the grace period',
      () async {
        final restream = controller();

        await restream.start(
          source: source,
          headers: const {},
          keys: const {'kid': 'key'},
        );

        // The graceful kill already ended the cooperative fake, so its exit
        // code settles before the grace timeout.
        await restream.stop();

        expect(process.kills, 1);
        expect(process.hardKills, 0);
      },
    );

    test('keeps only the most recent diagnostic lines', () async {
      final restream = controller(maxDiagnostics: 2);

      await restream.start(
        source: source,
        headers: const {},
        keys: const {'kid': 'key'},
      );

      process.stderrController.add('first failure\n');
      process.stderrController.add('second failure\n');
      process.stderrController.add('third failure\n');

      await pumpEventQueue();

      expect(restream.diagnostics, ['second failure', 'third failure']);

      await restream.stop();
    });

    test('fails with a generic error when the decoder cannot start', () async {
      final restream = controller();

      final failing = ClearKeyRestream(
        locator: FfmpegLocator(
          environment: const {'PATH': ''},
          exists: (_) => false,
        ),
        startProcess: (_, _) async => process,
        loadCapabilities: (_) async =>
            const FfmpegCapabilities(supportsMultipleKeys: false),
      );

      await expectLater(
        failing.start(
          source: source,
          headers: const {},
          keys: const {'k': 'v'},
        ),
        throwsA(
          isA<AppException>().having(
            (error) => error.message,
            'message',
            'The media decoder runtime is missing.',
          ),
        ),
      );

      await restream.stop();
    });

    test('restarts cleanly on a second start for channel zapping', () async {
      final restream = controller();

      await restream.start(
        source: source,
        headers: const {},
        keys: const {'k': 'v'},
      );

      final first = process;
      process = FakeRestreamProcess();

      await restream.start(
        source: source,
        headers: const {},
        keys: const {'k': 'v2'},
      );

      expect(first.kills, 1);
      expect(startedCommands, hasLength(2));
      expect(startedCommands.last, contains('v2'));

      await restream.stop();
    });

    test('respawns a dead decoder keeping the same playback URL', () async {
      final processes = <FakeRestreamProcess>[];

      final restream = ClearKeyRestream(
        locator: FfmpegLocator(
          environment: {'PATH': executableDirectory},
          exists: (path) => path == executable,
        ),
        respawnBackoff: const Duration(milliseconds: 10),
        killTimeout: const Duration(milliseconds: 50),
        startProcess: (exe, args) async {
          final fake = FakeRestreamProcess();
          processes.add(fake);
          return fake;
        },
        manifestFetcher: FakeManifestFetcher(),
        loadCapabilities: (_) async =>
            const FfmpegCapabilities(supportsMultipleKeys: false),
      );

      final playback = await restream.start(
        source: source,
        headers: const {},
        keys: const {'k': 'v'},
      );

      final url = playback.playbackUrl;

      processes.first.exit(255);

      await Future<void>.delayed(const Duration(milliseconds: 80));

      expect(processes, hasLength(2), reason: 'the supervisor respawned');

      // The relay kept the same tokenized URL and still serves responses.
      final client = HttpClient();
      final request = await client.getUrl(url);
      final responseFuture = request.close();

      await Future<void>.delayed(const Duration(milliseconds: 20));

      final response = await responseFuture;

      expect(response.statusCode, HttpStatus.ok);

      client.close(force: true);

      await restream.stop();

      expect(processes.last.kills, 1);
    });

    test('gives up after the respawn budget and closes the relay', () async {
      var spawns = 0;

      final restream = ClearKeyRestream(
        locator: FfmpegLocator(
          environment: {'PATH': executableDirectory},
          exists: (path) => path == executable,
        ),
        maxRespawns: 2,
        respawnBackoff: const Duration(milliseconds: 5),
        killTimeout: const Duration(milliseconds: 20),
        startProcess: (exe, args) async {
          spawns++;
          return FakeRestreamProcess()..exit(255);
        },
        manifestFetcher: FakeManifestFetcher(),
        loadCapabilities: (_) async =>
            const FfmpegCapabilities(supportsMultipleKeys: false),
      );

      final playback = await restream.start(
        source: source,
        headers: const {},
        keys: const {'k': 'v'},
      );

      final url = playback.playbackUrl;

      await Future<void>.delayed(const Duration(milliseconds: 120));

      expect(spawns, 3, reason: 'initial spawn plus the two respawns');

      // The relay is closed: a reconnect attempt fails outright instead of
      // hanging, so the player retry flow takes over.
      final client = HttpClient();

      await expectLater(
        client.getUrl(url).then((request) => request.close()),
        throwsA(isA<Exception>()),
      );

      client.close(force: true);

      await restream.stop();
    });
  });
}
