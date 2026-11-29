import 'package:flutter_test/flutter_test.dart';
import 'package:denuczi_tv/features/library/domain/media_models.dart';
import 'package:denuczi_tv/features/m3u/domain/m3u_drm.dart';
import 'package:denuczi_tv/features/m3u/domain/m3u_playlist.dart';

void main() {
  const parser = M3uPlaylistParser();

  test('parses optional metadata and a plain HTTP stream', () {
    final playlist = parser.parse('''#EXTM3U
#EXTINF:-1 tvg-id="example" tvg-name="News" tvg-logo="https://example.org/logo.png" group-title="General",News HD
https://media.example.org/live.m3u8
#EXTINF:-1,Untitled channel
https://media.example.org/live2.ts
''');
    expect(playlist.entries, hasLength(2));
    expect(playlist.entries.first.kind, LibraryKind.live);
    expect(playlist.entries.first.title, 'News HD');
    expect(playlist.entries.first.categoryId, 'General');
    expect(playlist.entries.first.channelNumber, 1);
    expect(playlist.entries.last.channelNumber, 2);
    expect(playlist.streamFor(playlist.entries.first.id)?.headers, isEmpty);
  });

  test('accepts an Extended M3U header with playlist attributes', () {
    final playlist = parser.parse(
      '''#EXTM3U url-tvg="https://example.org/epg.xml"
#EXTINF:-1,News
https://media.example.org/news.m3u8
''',
    );
    expect(playlist.entries.single.title, 'News');
  });

  test('same URL with different access headers remains separate', () {
    final playlist = parser.parse('''#EXTM3U
#EXTINF:-1,First
https://media.example.org/live.m3u8|origin=https://one.example
#EXTINF:-1,Second
https://media.example.org/live.m3u8|origin=https://two.example
''');
    expect(playlist.entries, hasLength(2));
    expect(playlist.entries[0].id, isNot(playlist.entries[1].id));
  });

  test('supports ampersand-separated, case-insensitive pipe headers', () {
    final playlist = parser.parse('''#EXTM3U
#EXTINF:-1,Protected
https://media.example.org/index.m3u8|referer=https://site.example/&user-agent=Mozilla/5.0%20(Windows%20NT%2010.0)&origin=https://site.example
''');
    final headers = playlist.streamFor(playlist.entries.single.id)!.headers;
    expect(headers, {
      'User-Agent': 'Mozilla/5.0 (Windows NT 10.0)',
      'Referer': 'https://site.example/',
      'Origin': 'https://site.example',
    });
  });

  test('supports repeated pipe delimiters in any order', () {
    final playlist = parser.parse('''#EXTM3U
#EXTINF:-1,Protected
https://media.example.org/index.m3u8|origin=https://site.example|User-Agent=Demo%20Agent|referer=https://site.example/
''');
    final headers = playlist.streamFor(playlist.entries.single.id)!.headers;
    expect(headers['User-Agent'], 'Demo Agent');
    expect(headers['Referer'], 'https://site.example/');
    expect(headers['Origin'], 'https://site.example');
  });

  test('classifies VOD explicitly without treating groups as media types', () {
    final playlist = parser.parse('''#EXTM3U
#EXTINF:-1 group-title="Terror",Movie with an HLS URL
#EXT-X-PLAYLIST-TYPE:VOD
https://media.example.org/film.m3u8
#EXTINF:-1 group-title="Movies",Live movie channel
https://media.example.org/live/channel.ts
#EXTINF:-1 group-title="News",Direct movie
https://media.example.org/movies/film.mp4?token=some-token
''');
    expect(playlist.forKind(LibraryKind.movies, 'a'), hasLength(2));
    expect(playlist.forKind(LibraryKind.live, 'a'), hasLength(1));
    expect(
      playlist.forKind(LibraryKind.live, 'a').single.title,
      'Live movie channel',
    );
    expect(playlist.forKind(LibraryKind.series, 'a'), isEmpty);
    expect(playlist.entries.every((e) => e.sourceScope.isEmpty), isTrue);
    expect(
      playlist.forKind(LibraryKind.movies, 'scope').first.sourceScope,
      'scope',
    );
  });

  test('classifies only explicit VOD or direct MP4, MKV and AVI media', () {
    final playlist = parser.parse('''#EXTM3U
#EXTINF:-1 group-title="Cine" tvg-type="movie",Cinema channel
https://media.example.org/live/cine.m3u8
#EXTINF:-1 group-title="VOD",Movies channel
https://media.example.org/channels/movies.ts
#EXTINF:-1 group-title="General",MP4 file
https://media.example.org/film.MP4?auth=value
#EXTINF:-1 group-title="General",MKV file
https://media.example.org/film.mkv
#EXTINF:-1 group-title="General",AVI file
https://media.example.org/film.avi
#EXTINF:-1,Unmarked HLS movie-like name
https://media.example.org/film.m3u8
''');
    expect(
      playlist.forKind(LibraryKind.live, 'scope').map((entry) => entry.title),
      ['Cinema channel', 'Movies channel', 'Unmarked HLS movie-like name'],
    );
    expect(
      playlist.forKind(LibraryKind.movies, 'scope').map((entry) => entry.title),
      ['MP4 file', 'MKV file', 'AVI file'],
    );
    expect(playlist.forKind(LibraryKind.series, 'scope'), isEmpty);
  });

  test('VOD markers apply only to the entry that follows their EXTINF', () {
    final playlist = parser.parse('''#EXTM3U
#EXT-X-PLAYLIST-TYPE:VOD
#EXTINF:-1,Live before a movie
https://media.example.org/live-before.m3u8
#EXTINF:-1,Film by marker
#EXT-X-PLAYLIST-TYPE:VOD
https://media.example.org/film.m3u8|origin=https://media.example.org
#EXTINF:-1,Live after a movie
https://media.example.org/live-after.m3u8
''');
    expect(playlist.entries.map((entry) => entry.kind), [
      LibraryKind.live,
      LibraryKind.movies,
      LibraryKind.live,
    ]);
    expect(playlist.entries.map((entry) => entry.channelNumber), [1, null, 2]);
    expect(
      playlist.streamFor(playlist.entries[1].id)?.headers['Origin'],
      'https://media.example.org',
    );
  });

  test('dangling VOD markers do not create playable entries', () {
    expect(
      () => parser.parse('''#EXTM3U
#EXTINF:-1,No URL
#EXT-X-PLAYLIST-TYPE:VOD
'''),
      throwsA(isA<Exception>()),
    );
  });

  test('still rejects genuine VOD HLS manifests with media segments', () {
    expect(
      () => parser.parse('''#EXTM3U
#EXT-X-VERSION:3
#EXT-X-PLAYLIST-TYPE:VOD
#EXT-X-TARGETDURATION:8
#EXTINF:7.0,
segment0001.ts
#EXT-X-ENDLIST
'''),
      throwsA(isA<Exception>()),
    );
  });

  test(
    'reclassifying a previous channel does not change its stream identity',
    () {
      const live = '''#EXTM3U
#EXTINF:-1,Movie
https://media.example.org/film.m3u8
''';
      const movie = '''#EXTM3U
#EXTINF:-1,Movie
#EXT-X-PLAYLIST-TYPE:VOD
https://media.example.org/film.m3u8
''';
      final previous = parser.parse(live).entries.single;
      final current = parser.parse(movie).entries.single;
      expect(current.id, previous.id);
      expect(previous.kind, LibraryKind.live);
      expect(current.kind, LibraryKind.movies);
    },
  );

  test('keeps identity stable when list order changes', () {
    const a = '#EXTINF:-1,One\nhttps://media.example.org/one.ts\n';
    const b = '#EXTINF:-1,Two\nhttps://media.example.org/two.ts\n';
    final first = parser.parse('#EXTM3U\n$a$b');
    final second = parser.parse('#EXTM3U\n$b$a');
    expect(first.entries.first.id, second.entries.last.id);
  });

  test('resolves relative media URLs against final playlist URL', () {
    final playlist = parser.parse('''#EXTM3U
#EXTINF:-1,One
../channel/index.m3u8
''', baseUri: Uri.parse('https://example.org/iptv/live/list.m3u'));
    expect(
      playlist.streamFor(playlist.entries.single.id)!.uri.toString(),
      'https://example.org/iptv/channel/index.m3u8',
    );
  });

  test('rejects HLS manifests instead of making segments into channels', () {
    expect(
      () => parser.parse('''#EXTM3U
#EXT-X-TARGETDURATION:10
#EXTINF:9.0,
segment1.ts
'''),
      throwsA(isA<Exception>()),
    );
  });

  test('skips unsupported header names, duplicates, and header injection', () {
    final playlist = parser.parse('''#EXTM3U
#EXTINF:-1,Unknown header
https://media.example.org/one.m3u8|host=evil.example
#EXTINF:-1,Duplicate
https://media.example.org/two.m3u8|origin=https://example.org|origin=https://bad.example
#EXTINF:-1,CRLF
https://media.example.org/three.m3u8|user-agent=hello%0D%0AHost:evil
#EXTINF:-1,Valid
https://media.example.org/four.m3u8
''');
    expect(playlist.entries.single.title, 'Valid');
  });

  test('skips unsafe URL schemes without contacting them', () {
    final playlist = parser.parse('''#EXTM3U
#EXTINF:-1,Local file
file:///etc/passwd
#EXTINF:-1,Regular
https://media.example.org/live.m3u8
''');
    expect(playlist.entries.single.title, 'Regular');
  });

  test('parses the KODIPROP ClearKey example verbatim', () {
    final playlist = parser.parse('''#EXTM3U
#EXTINF:-1 tvg-id="0701" tvg-logo="https://logo.com/opcional" tvg-name="ejemplo canal" group-title="Internacional",Ejemplo canal
#KODIPROP:inputstreamaddon=inputstream.adaptive
#KODIPROP:inputstream.adaptive.manifest_type=dash
#KODIPROP:inputstream.adaptive.license_type=org.w3.clearkey
#KODIPROP:inputstream.adaptive.license_key=f55aec775d92cea41ea0f80b8615495a:8927f326931c6a5af38d0cd7cd744338
https://ejemplo.com/example.mpd|Origin=https://origin.com.ar/|Referer=https://referer.com.ar/|User-Agent=Mozilla/5.0 (Linux; Android 12; TLC) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/152.0.0.0 Mobile Safari/537.36
''');
    final entry = playlist.entries.single;
    expect(entry.title, 'Ejemplo canal');
    expect(entry.categoryId, 'Internacional');
    final stream = playlist.streamFor(entry.id)!;
    expect(stream.headers, {
      'User-Agent':
          'Mozilla/5.0 (Linux; Android 12; TLC) AppleWebKit/537.36 (KHTML, '
          'like Gecko) Chrome/152.0.0.0 Mobile Safari/537.36',
      'Origin': 'https://origin.com.ar/',
      'Referer': 'https://referer.com.ar/',
    });
    final drm = stream.drm!;
    expect(drm.type, M3uDrmType.clearKey);
    expect(drm.isSupported, isTrue);
    expect(drm.keys, {
      'f55aec775d92cea41ea0f80b8615495a':
          '8927f326931c6a5af38d0cd7cd744338',
    });
    expect(drm.licenseUrl, isNull);
  });

  test('parses the DSports entry with a bare clearkey license type', () {
    final playlist = parser.parse('''#EXTM3U
#EXTINF:-1 tvg-name="DSports (OP 2)" group-title="Deportes" tvg-logo="https://upload.wikimedia.org/wikipedia/commons/5/5a/DSports.png" group-title="Deportes",DSports
#KODIPROP:inputstreamaddon=inputstream.adaptive
#KODIPROP:inputstream.adaptive.manifest_type=dash
#KODIPROP:inputstream.adaptive.license_type=clearkey
#KODIPROP:inputstream.adaptive.license_key=f8b207c10f3f76aeba32a360ec52b9e4:afad49d20eb39670e93e371c1d669921
https://provider.example/live/cenc.mpd|Referer=https://amazonprime.com/|User-Agent=Mozilla/5.0 (Linux; Android 12; TLC) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/152.0.0.0 Mobile Safari/537.36
''');
    final entry = playlist.entries.single;
    expect(entry.title, 'DSports');
    expect(entry.categoryId, 'Deportes');
    final stream = playlist.streamFor(entry.id)!;
    expect(stream.headers['Referer'], 'https://amazonprime.com/');
    final drm = stream.drm!;
    expect(drm.type, M3uDrmType.clearKey);
    expect(drm.isSupported, isTrue);
    expect(drm.keys, {
      'f8b207c10f3f76aeba32a360ec52b9e4':
          'afad49d20eb39670e93e371c1d669921',
    });
  });

  test('parses a live HLS entry with a raw-space user agent', () {
    final playlist = parser.parse('''#EXTM3U
#EXTINF:-1 tvg-logo="https://motorvision.tv/logo.png",Motorvisión
https://jmp2.uk/example.m3u8|User-Agent=Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/152.0.0.0 Safari/537.36
''');
    expect(
      playlist.streamFor(playlist.entries.single.id)!.headers,
      {
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
            '(KHTML, like Gecko) Chrome/152.0.0.0 Safari/537.36',
      },
    );
  });

  test('accepts KODIPROP directives placed before the EXTINF', () {
    final playlist = parser.parse('''#EXTM3U
#KODIPROP:inputstream.adaptive.license_type=org.w3.clearkey
#KODIPROP:inputstream.adaptive.license_key=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
#EXTINF:-1,Protected
https://media.example.org/live.mpd
#EXTINF:-1,Plain
https://media.example.org/other.mpd
''');
    expect(playlist.entries, hasLength(2));
    expect(playlist.streamFor(playlist.entries[0].id)!.drm, isNotNull);
    expect(playlist.streamFor(playlist.entries[1].id)!.drm, isNull);
  });

  test('parses multiple ClearKey pairs in one license', () {
    final playlist = parser.parse('''#EXTM3U
#EXTINF:-1,Two keys
#KODIPROP:inputstream.adaptive.license_type=org.w3.clearkey
#KODIPROP:inputstream.adaptive.license_key=0123456789abcdef0123456789abcdef:deadbeefdeadbeefdeadbeefdeadbeef,aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa:01010101010101010101010101010101
https://media.example.org/live.mpd
''');
    expect(playlist.streamFor(playlist.entries.single.id)!.drm!.keys, {
      '0123456789abcdef0123456789abcdef':
          'deadbeefdeadbeefdeadbeefdeadbeef',
      'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa':
          '01010101010101010101010101010101',
    });
  });

  test('decodes base64url ClearKey pairs into hex', () {
    final playlist = parser.parse('''#EXTM3U
#EXTINF:-1,Base64 keys
#KODIPROP:inputstream.adaptive.license_type=org.w3.clearkey
#KODIPROP:inputstream.adaptive.license_key=AAAAAAAAAAAAAAAAAAAAAA:AQEBAQEBAQEBAQEBAQEBAQ
https://media.example.org/live.mpd
''');
    expect(playlist.streamFor(playlist.entries.single.id)!.drm!.keys, {
      '00000000000000000000000000000000':
          '01010101010101010101010101010101',
    });
  });

  test('parses a ClearKey license server with its headers', () {
    final playlist = parser.parse('''#EXTM3U
#EXTINF:-1,Server keys
#KODIPROP:inputstream.adaptive.license_type=org.w3.clearkey
#KODIPROP:inputstream.adaptive.license_key=https://license.example/clearkey|Content-Type=application/json|X-Custom=token123|R{SSM}
https://media.example.org/live.mpd
''');
    final drm = playlist.streamFor(playlist.entries.single.id)!.drm!;
    expect(drm.type, M3uDrmType.clearKey);
    expect(drm.keys, isEmpty);
    expect(drm.licenseUrl, Uri.parse('https://license.example/clearkey'));
    expect(drm.licenseHeaders, {
      'Content-Type': 'application/json',
      'X-Custom': 'token123',
    });
  });

  test('skips entries whose ClearKey license is malformed', () {
    final playlist = parser.parse('''#EXTM3U
#EXTINF:-1,Broken hex
#KODIPROP:inputstream.adaptive.license_type=org.w3.clearkey
#KODIPROP:inputstream.adaptive.license_key=zz:yy
https://media.example.org/broken.mpd
#EXTINF:-1,Healthy
https://media.example.org/healthy.m3u8
''');
    expect(playlist.entries.single.title, 'Healthy');
  });

  test('keeps widevine entries with an unsupported protection', () {
    final playlist = parser.parse('''#EXTM3U
#EXTINF:-1,Widevine
#KODIPROP:inputstream.adaptive.license_type=com.widevine.alpha
#KODIPROP:inputstream.adaptive.license_key=https://license.example/wv|X-Token=abc
https://media.example.org/live.mpd
#EXTINF:-1,Unknown scheme
#KODIPROP:inputstream.adaptive.license_type=com.example.custom
https://media.example.org/custom.mpd
''');
    expect(playlist.entries, hasLength(2));
    expect(
      playlist.streamFor(playlist.entries[0].id)!.drm,
      isA<M3uDrm>()
          .having((drm) => drm.type, 'type', M3uDrmType.widevine)
          .having((drm) => drm.isSupported, 'supported', isFalse),
    );
    expect(
      playlist.streamFor(playlist.entries[1].id)!.drm!.type,
      M3uDrmType.unknown,
    );
  });

  test('same URL and headers with different keys remain distinct', () {
    const url = 'https://media.example.org/live.mpd';
    final playlist = parser.parse('''#EXTM3U
#EXTINF:-1,First
#KODIPROP:inputstream.adaptive.license_type=org.w3.clearkey
#KODIPROP:inputstream.adaptive.license_key=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa:01010101010101010101010101010101
$url
#EXTINF:-1,Second
#KODIPROP:inputstream.adaptive.license_type=org.w3.clearkey
#KODIPROP:inputstream.adaptive.license_key=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa:02020202020202020202020202020202
$url
''');
    expect(playlist.entries, hasLength(2));
    expect(playlist.entries[0].id, isNot(playlist.entries[1].id));
  });

  test('ignores unknown KODIPROP directives on a plain entry', () {
    final playlist = parser.parse('''#EXTM3U
#EXTINF:-1,Deinterlaced
#KODIPROP:deinterlace=1
#KODIPROP:inputstreamaddon=inputstream.adaptive
https://media.example.org/live.m3u8
''');
    final stream = playlist.streamFor(playlist.entries.single.id)!;
    expect(stream.drm, isNull);
    expect(stream.headers, isEmpty);
  });
}
