import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:denuczi_tv/core/errors/app_exception.dart';
import 'package:denuczi_tv/features/player/data/clearkey_license_client.dart';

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

String hex(List<int> bytes) =>
    bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();

void main() {
  final licenseUrl = Uri.parse('https://license.example/clearkey');

  late Dio dio;
  late ClearKeyLicenseClient client;

  setUp(() {
    dio = Dio();
    client = ClearKeyLicenseClient(dio);
  });

  tearDown(() => dio.close(force: true));

  test('converts octet keys, including base64url KIDs, into hex', () async {
    final keyBytes = List.filled(16, 0x01);
    final kidBytes = List.filled(16, 0xab);
    dio.httpClientAdapter = FakeAdapter(
      (options) => ResponseBody.fromString(
        jsonEncode({
          'keys': [
            {
              'kty': 'oct',
              'k': base64Url.encode(keyBytes),
              'kid': base64Url.encode(kidBytes),
            },
          ],
        }),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      ),
    );
    final keys = await client.fetch(licenseUrl, const {});
    expect(keys, {hex(kidBytes): hex(keyBytes)});
  });

  test('tolerates a key without a KID', () async {
    final keyBytes = List.filled(16, 0x22);
    dio.httpClientAdapter = FakeAdapter(
      (options) => ResponseBody.fromString(
        jsonEncode({
          'keys': [
            {'kty': 'oct', 'k': base64Url.encode(keyBytes)},
          ],
        }),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      ),
    );
    final keys = await client.fetch(licenseUrl, const {});
    expect(keys, {'': hex(keyBytes)});
  });

  test('throws when the license carries no usable keys', () async {
    dio.httpClientAdapter = FakeAdapter(
      (options) => ResponseBody.fromString(jsonEncode({'keys': []}), 200),
    );
    await expectLater(
      client.fetch(licenseUrl, const {}),
      throwsA(isA<AppException>()),
    );
  });

  test('maps transport failures to user-safe errors', () async {
    dio.httpClientAdapter = FakeAdapter(
      (options) => throw DioException.connectionError(
        requestOptions: options,
        reason: 'refused',
      ),
    );
    await expectLater(
      client.fetch(licenseUrl, const {}),
      throwsA(
        isA<AppException>().having(
          (error) => error.message,
          'message',
          'Could not connect to the server.',
        ),
      ),
    );
  });
}
