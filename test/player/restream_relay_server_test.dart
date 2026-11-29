import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:denuczi_tv/features/player/domain/restream_relay_server.dart';

void main() {
  // A fixed seed makes the session token deterministic for path checks.
  late RestreamRelayServer relay;
  late StreamController<List<int>> upstream;
  late Uri url;

  setUp(() async {
    relay = RestreamRelayServer(random: Random(42));
    upstream = StreamController<List<int>>();
    await relay.start(upstream.stream);
    url = relay.url;
  });

  tearDown(() async {
    await relay.stop();
    await upstream.close();
  });

  test('serves a freshly generated manifest on the tokenized path', () async {
    var builds = 0;
    final owned = RestreamRelayServer(
      random: Random(9),
      manifestProvider: () async => utf8.encode('<MPD count="${++builds}"/>'),
    );
    await owned.start();
    final manifestUrl = owned.manifestUrl!;
    expect(manifestUrl.path, endsWith('manifest.mpd'));

    final client = HttpClient();
    for (var expected = 1; expected <= 2; expected++) {
      final response = await (await client.getUrl(manifestUrl)).close();
      expect(response.statusCode, HttpStatus.ok);
      expect(response.headers.value('content-type'), 'application/dash+xml');
      final body = await response.transform(utf8.decoder).join();
      expect(body, '<MPD count="$expected"/>');
    }

    // The stream path still 404s for manifest-less relays and forged tokens.
    expect(owned.url.path, isNot(manifestUrl.path));
    client.close(force: true);
    await owned.stop();
  });

  test('serves the upstream bytes under the tokenized path', () async {
    final client = HttpClient();
    final request = await client.getUrl(url);
    // An HttpResponse transmits its header block with the first body write,
    // so the stream starts flowing before the response is awaited.
    final responseFuture = request.close();
    upstream.add([1, 2, 3]);
    upstream.add([4, 5]);
    await upstream.close();
    final response = await responseFuture;
    expect(response.statusCode, HttpStatus.ok);
    expect(response.headers.value('content-type'), 'video/mp2t');

    final received = <int>[];
    await response.listen(received.addAll).asFuture<void>();
    expect(received, [1, 2, 3, 4, 5]);
    client.close(force: true);
  });

  test('rejects unknown paths without exposing the stream', () async {
    final client = HttpClient();
    final hijack = await client.getUrl(
      Uri.parse('http://127.0.0.1:${url.port}/stream.ts'),
    );
    final response = await hijack.close();
    expect(response.statusCode, HttpStatus.notFound);
    await response.listen(null).asFuture<void>().catchError((Object _) {});

    final forged = await client.getUrl(
      Uri.parse(
        'http://127.0.0.1:${url.port}/'
        '00000000000000000000000000000000/stream.ts',
      ),
    );
    expect((await forged.close()).statusCode, HttpStatus.notFound);
    client.close(force: true);
  });

  test('buffers the stream head until the first client connects', () async {
    upstream.add([9, 9]);
    await pumpEventQueue();

    final client = HttpClient();
    final response = await (await client.getUrl(url)).close();
    final received = <int>[];
    final done = response.listen(received.addAll).asFuture<void>();
    upstream.add([7]);
    await upstream.close();
    await done;
    expect(received, [9, 9, 7]);
    client.close(force: true);
  });

  test('a reattached upstream revives the stream for late consumers', () async {
    // Fresh relay without an initial upstream: the supervisor attaches and
    // re-attaches sources while the playback URL stays stable.
    final owned = RestreamRelayServer(random: Random(7));
    final ownedUpstream = StreamController<List<int>>();
    await owned.start();
    final ownedUrl = owned.url;
    await owned.attach(ownedUpstream.stream);
    await ownedUpstream.close(); // decoder died

    final revived = StreamController<List<int>>();
    await owned.attach(revived.stream);
    final client = HttpClient();
    final request = await client.getUrl(ownedUrl);
    final responseFuture = request.close();
    revived.add([6]);
    await revived.close();
    final received = <int>[];
    await (await responseFuture).listen(received.addAll).asFuture<void>();
    expect(received, [6]);
    client.close(force: true);
    await owned.stop();
  });

  test('closes a stale consumer when a new one connects', () async {
    final client = HttpClient();
    final firstRequest = await client.getUrl(url);
    var firstCompleted = false;
    unawaited(
      firstRequest.close().whenComplete(() => firstCompleted = true),
    );
    // Let the loopback round trip settle: the first GET attaches its client.
    await Future<void>.delayed(const Duration(milliseconds: 50));

    final secondRequest = await client.getUrl(url);
    final secondFuture = secondRequest.close();
    // The second GET evicts the stale consumer, which closes the first
    // response — the only client-observable signal of the switch.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(firstCompleted, isTrue, reason: 'the stale consumer must be closed');

    upstream.add([8]);
    await upstream.close();
    final received = <int>[];
    await (await secondFuture).listen(received.addAll).asFuture<void>();
    expect(received, [8]);
    client.close(force: true);
  });
}
