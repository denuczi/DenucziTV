import 'dart:convert';

import 'package:dio/dio.dart';

import '../../../core/errors/app_exception.dart';

/// Fetches W3C ClearKey licenses and converts them into hex key pairs.
///
/// A license response contains
/// `{"keys":[{"kty":"oct","k":"<base64url>","kid":"<base64url>"}]}`. The KID
/// is optional in practice: single-key content decrypts with the key alone,
/// so a missing KID is tolerated.
final class ClearKeyLicenseClient {
  ClearKeyLicenseClient(this._dio);

  final Dio _dio;

  Future<Map<String, String>> fetch(
    Uri licenseUrl,
    Map<String, String> headers,
  ) async {
    final Map<String, dynamic>? payload;
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        licenseUrl.toString(),
        options: Options(headers: headers),
      );
      payload = response.data;
    } on DioException catch (error) {
      throw AppException.fromNetwork(error);
    }
    final entries = payload?['keys'];
    if (entries is! List || entries.isEmpty) {
      throw const AppException('The license server returned no keys.');
    }
    final keys = <String, String>{};
    for (final entry in entries) {
      if (entry is! Map || entry['kty'] != 'oct') continue;
      final key = _hexFromBase64Url(entry['k'] as String?);
      if (key == null) continue;
      final kid = _hexFromBase64Url(entry['kid'] as String?) ?? '';
      if (keys.containsKey(kid)) {
        throw const AppException('The license returned duplicate keys.');
      }
      keys[kid] = key;
    }
    if (keys.isEmpty) {
      throw const AppException('The license returned no usable keys.');
    }
    return Map.unmodifiable(keys);
  }

  String? _hexFromBase64Url(String? value) {
    if (value == null || value.isEmpty) return null;
    try {
      final bytes = base64Url.decode(base64Url.normalize(value));
      if (bytes.isEmpty) return null;
      return bytes
          .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
          .join();
    } on FormatException {
      return null;
    }
  }
}
