/// Content protection schemes declared by an Extended M3U entry.
enum M3uDrmType {
  /// W3C Common Encryption with keys shipped inline in the playlist. IPTV
  /// lists spell the scheme in several ways, from the Kodi canonical form to
  /// a bare `clearkey`.
  clearKey(['clearkey', 'org.w3.clearkey', 'com.w3.clearkey', 'w3.clearkey']),

  /// Requires a Google CDM, which is not available on desktop.
  widevine(['widevine', 'com.widevine.alpha']),

  /// Requires a Microsoft CDM, which is not available on desktop.
  playready(['playready', 'com.microsoft.playready']),

  /// Any other `license_type`; playback must fail closed.
  unknown([]);

  const M3uDrmType(this._systemIds);

  final List<String> _systemIds;

  static M3uDrmType fromLicenseType(String value) {
    final normalized = value.trim().toLowerCase();
    for (final type in M3uDrmType.values) {
      if (type._systemIds.contains(normalized)) return type;
    }
    return unknown;
  }
}

/// The content protection of a single stream.
///
/// Like stream headers, these values are access credentials: never persist
/// them in SQLite or include them in logs.
final class M3uDrm {
  const M3uDrm({
    required this.type,
    this.keys = const {},
    this.licenseUrl,
    this.licenseHeaders = const {},
  });

  /// Creates an unsupported protection that must fail closed on playback.
  const M3uDrm.unsupported(this.type)
    : keys = const {},
      licenseUrl = null,
      licenseHeaders = const {};

  /// Creates a ClearKey protection from inline [keys] (KID hex -> key hex).
  const M3uDrm.clearKey(this.keys)
    : type = M3uDrmType.clearKey,
      licenseUrl = null,
      licenseHeaders = const {};

  /// Creates a ClearKey protection resolved by a license server.
  const M3uDrm.clearKeyServer({
    required this.licenseUrl,
    this.licenseHeaders = const {},
  }) : type = M3uDrmType.clearKey,
       keys = const {};

  final M3uDrmType type;

  /// ClearKey pairs as lowercase hex: key identifier (KID) -> key.
  final Map<String, String> keys;

  /// A ClearKey license server returning a W3C ClearKey JSON response.
  final Uri? licenseUrl;

  /// Headers sent to [licenseUrl], exactly as supplied by the playlist.
  final Map<String, String> licenseHeaders;

  /// Whether playback is possible without a content decryption module.
  bool get isSupported => type == M3uDrmType.clearKey;

  /// A canonical description used for the entry identity, so the same URL
  /// protected with different keys remains a distinct channel.
  String get identity =>
      '$type|${licenseUrl ?? ''}|'
      '${(keys.entries.toList()..sort((a, b) => a.key.compareTo(b.key)))
          .map((entry) => '${entry.key}:${entry.value}')
          .join(',')}';
}
