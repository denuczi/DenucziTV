import 'dart:convert';

import '../../../core/errors/app_exception.dart';
import 'm3u_drm.dart';

/// Parses the `#KODIPROP:` directives of `inputstream.adaptive` into an
/// [M3uDrm]. Unknown directives are ignored so unrelated properties (for
/// example `deinterlace`) never reject an otherwise playable entry.
final class M3uKodiPropParser {
  const M3uKodiPropParser();

  static const _prefix = 'inputstream.adaptive.';
  static const _licenseType = '${_prefix}license_type';
  static const _licenseKey = '${_prefix}license_key';

  static final RegExp _hexKey = RegExp(r'^[0-9a-f]{32}$');
  static final RegExp _base64UrlKey = RegExp(r'^[A-Za-z0-9_-]{22}$');
  static final RegExp _headerName = RegExp(r"^[!#$%&'*+.^_`|~0-9A-Za-z-]+$");
  static final RegExp _placeholder = RegExp(r'^[RD]\{SSM\}$');
  static final RegExp _controls = RegExp(r'[\x00-\x1f\x7f]');

  /// Resolves the protection declared by the lowercased [properties] of the
  /// entry that awaits its URL, or `null` when the entry is not protected.
  ///
  /// Throws an [AppException] for a malformed ClearKey license: the entry is
  /// not playable and the caller skips it. A declared but unrecognized scheme
  /// is returned as unsupported so the user gets a precise failure instead of
  /// silence.
  M3uDrm? parse(Map<String, String> properties) {
    final licenseType = properties[_licenseType]?.trim();
    if (licenseType == null || licenseType.isEmpty) return null;
    final type = M3uDrmType.fromLicenseType(licenseType);
    if (type != M3uDrmType.clearKey) return M3uDrm.unsupported(type);
    final license = properties[_licenseKey]?.trim();
    if (license == null || license.isEmpty) {
      throw const AppException('The ClearKey license is missing.');
    }
    // The server form always carries a `|` separator; inline keys never do.
    return license.contains('|')
        ? _parseLicenseServer(license)
        : _parseInlineKeys(license);
  }

  static M3uDrm _parseInlineKeys(String license) {
    final keys = <String, String>{};
    for (final pair in license.split(',')) {
      final separator = pair.indexOf(':');
      if (separator <= 0) throw const AppException('Invalid ClearKey license.');
      final kid = _decodeKey(pair.substring(0, separator));
      final key = _decodeKey(pair.substring(separator + 1));
      if (keys.containsKey(kid)) {
        throw const AppException('Duplicate ClearKey.');
      }
      keys[kid] = key;
    }
    return M3uDrm.clearKey(Map.unmodifiable(keys));
  }

  /// Kodi's `url|Header=Value|...|R{SSM}` form: a license server plus its
  /// headers. The trailing `R{SSM}`/`D{SSM}` placeholder carries no data.
  static M3uDrm _parseLicenseServer(String license) {
    final segments = license.split('|');
    final address = segments.first.trim();
    final uri = Uri.tryParse(address);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment) {
      throw const AppException('Invalid ClearKey license server.');
    }
    final headers = <String, String>{};
    for (final segment in segments.skip(1)) {
      final trimmed = segment.trim();
      if (trimmed.isEmpty || _placeholder.hasMatch(trimmed)) continue;
      final equals = trimmed.indexOf('=');
      if (equals <= 0) throw const AppException('Invalid license header.');
      final name = trimmed.substring(0, equals).trim();
      final value = trimmed.substring(equals + 1).trim();
      if (!_headerName.hasMatch(name) ||
          value.isEmpty ||
          value.length > 2048 ||
          _controls.hasMatch(value)) {
        throw const AppException('Invalid license header.');
      }
      if (headers.containsKey(name)) {
        throw const AppException('Duplicate license header.');
      }
      headers[name] = value;
    }
    return M3uDrm.clearKeyServer(
      licenseUrl: uri,
      licenseHeaders: Map.unmodifiable(headers),
    );
  }

  /// Kodi accepts both hex and base64url 16-byte values. Hex is normalized
  /// to lowercase; base64url must keep its original case to stay decodable.
  static String _decodeKey(String value) {
    final trimmed = value.trim();
    final lowered = trimmed.toLowerCase();
    if (_hexKey.hasMatch(lowered)) return lowered;
    if (!_base64UrlKey.hasMatch(trimmed)) {
      throw const AppException('Invalid ClearKey license.');
    }
    final bytes = base64Url.decode(base64Url.normalize(trimmed));
    if (bytes.length != 16) {
      throw const AppException('Invalid ClearKey license.');
    }
    return bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  }
}
