import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:denuczi_tv/core/errors/app_exception.dart';
import 'package:denuczi_tv/features/player/domain/dash_manifest.dart';

final class FakeAdapter implements HttpClientAdapter {
  FakeAdapter(this.handler);

  final ResponseBody Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => handler(options);

  @override
  void close({bool force = false}) {}
}

ResponseBody mpd(String body) => ResponseBody.fromString(body, 200);

void main() {
  final entry = Uri.parse('https://provider.example/channel/a24');
  final signed = Uri.parse('https://cdn.example.net/signed/live.mpd');

  late Dio dio;
  late DashManifestFetcher fetcher;

  setUp(() {
    dio = Dio();
    fetcher = DashManifestFetcher(dio);
  });

  tearDown(() => dio.close(force: true));

  test('follows the provider redirect and keeps the final address', () async {
    dio.httpClientAdapter = FakeAdapter((options) {
      if (options.uri == entry) {
        return ResponseBody.fromString(
          '',
          302,
          headers: {
            'location': [signed.toString()],
          },
        );
      }
      return mpd('<MPD/>');
    });
    final manifest = await fetcher.fetch(entry, const {'User-Agent': 'Agent'});
    expect(manifest.url, signed);
    expect(manifest.bytes, utf8.encode('<MPD/>'));
  });

  test('refuses to downgrade a secure manifest to plain HTTP', () async {
    dio.httpClientAdapter = FakeAdapter((options) {
      return ResponseBody.fromString(
        '',
        302,
        headers: {
          'location': ['http://insecure.example/live.mpd'],
        },
      );
    });
    await expectLater(
      fetcher.fetch(entry, const {}),
      throwsA(
        isA<AppException>().having(
          (error) => error.message,
          'message',
          'The provider redirected a secure manifest insecurely.',
        ),
      ),
    );
  });

  test('rejects an empty manifest body', () async {
    dio.httpClientAdapter = FakeAdapter((options) => mpd(''));
    await expectLater(
      fetcher.fetch(entry, const {}),
      throwsA(isA<AppException>()),
    );
  });
}
