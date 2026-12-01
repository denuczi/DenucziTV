import 'package:dio/dio.dart';
import 'package:xml/xml.dart';

import '../../../core/errors/app_exception.dart';

/// One selectable video rendition of a DASH manifest.
final class DashQuality {
  const DashQuality({
    required this.id,
    required this.bandwidth,
    this.width,
    this.height,
    this.codecs,
  });

  final String id;
  final int bandwidth;
  final int? width;
  final int? height;
  final String? codecs;

  String get label {
    if (height != null) return '${height}p';
    return '${(bandwidth / 1000).round()} kbps';
  }
}

/// A DASH manifest fetched from a provider together with its final URL, so
/// relative segment URLs can be resolved against the redirect destination.
final class DashManifest {
  const DashManifest({required this.bytes, required this.url});

  final List<int> bytes;
  final Uri url;

  String get text => String.fromCharCodes(bytes);
}

/// Fetches DASH manifests following redirects manually: signed CDN URLs are
/// common for IPTV, and a demuxer that resolves relative segment URLs against
/// the pre-redirect address gets 404s. HTTPS never downgrades to HTTP.
abstract interface class ManifestFetcher {
  Future<DashManifest> fetch(Uri url, Map<String, String> headers);
}

final class DashManifestFetcher implements ManifestFetcher {
  DashManifestFetcher(this._dio);

  static const _maxRedirects = 5;

  final Dio _dio;

  @override
  Future<DashManifest> fetch(Uri url, Map<String, String> headers) async {
    var current = url;
    for (var redirects = 0; redirects < _maxRedirects; redirects++) {
      final Response<List<int>> response;
      try {
        response = await _dio.get<List<int>>(
          current.toString(),
          options: Options(
            responseType: ResponseType.bytes,
            headers: headers,
            followRedirects: false,
            validateStatus: (status) => status != null && status < 400,
          ),
        );
      } on DioException catch (error) {
        throw AppException.fromNetwork(error);
      }
      final status = response.statusCode ?? 0;
      if (status >= 300 && status < 400) {
        final location = response.headers.value('location');
        if (location == null || location.isEmpty) {
          throw const AppException(
            'The provider returned a redirect without a target.',
          );
        }
        final next = current.resolve(location.trim());
        if (current.scheme == 'https' && next.scheme != 'https') {
          throw const AppException(
            'The provider redirected a secure manifest insecurely.',
          );
        }
        current = next;
        continue;
      }
      if (status != 200) {
        throw AppException('The provider returned HTTP $status.');
      }
      final bytes = response.data;
      if (bytes == null || bytes.isEmpty) {
        throw const AppException('The provider returned an empty manifest.');
      }
      return DashManifest(bytes: bytes, url: current);
    }
    throw const AppException('The manifest redirected too many times.');
  }
}

/// Parses and rewrites DASH manifests so the player sees exactly one video
/// rendition: ffmpeg's DASH demuxer picks renditions on its own otherwise.
final class DashManifestFilter {
  const DashManifestFilter._();

  /// Video renditions across all periods, highest bandwidth first.
  static List<DashQuality> videoQualities(String xml) {
    final document = _parse(xml);
    final qualities = <DashQuality>[];
    for (final representation in _representations(document, videoOnly: true)) {
      final bandwidth = int.tryParse(
        representation.getAttribute('bandwidth') ?? '',
      );
      if (bandwidth == null) continue;
      qualities.add(
        DashQuality(
          id: representation.getAttribute('id') ?? '',
          bandwidth: bandwidth,
          width: int.tryParse(representation.getAttribute('width') ?? ''),
          height: int.tryParse(representation.getAttribute('height') ?? ''),
          codecs: representation.getAttribute('codecs'),
        ),
      );
    }
    qualities.sort((a, b) => b.bandwidth.compareTo(a.bandwidth));
    return List.unmodifiable(qualities);
  }

  /// Returns [xml] rewritten so every video adaptation set keeps only the
  /// rendition nearest to [bandwidth] (`null` = highest), relative segment
  /// URLs resolve against [base], and audio stays untouched. MPDs without
  /// video renditions are returned with the base URL injected only.
  static String apply(String xml, {required Uri base, int? bandwidth}) {
    final document = _parse(xml);
    final root = document.rootElement;
    final videos = _videoAdaptationSets(root);
    if (videos.isNotEmpty) {
      // Pick one rendition globally so exactly one video stream reaches the
      // demuxer, and prune every other video adaptation set.
      final candidates = <(XmlElement, DashQuality)>[];
      for (final set in videos) {
        for (final quality in _qualitiesOf(set)) {
          candidates.add((set, quality));
        }
      }
      if (candidates.isNotEmpty) {
        candidates.sort((a, b) => b.$2.bandwidth.compareTo(a.$2.bandwidth));
        final XmlElement chosenSet;
        final String chosenId;
        if (bandwidth == null) {
          chosenSet = candidates.first.$1;
          chosenId = candidates.first.$2.id;
        } else {
          final nearest = candidates.reduce(
            (a, b) =>
                (a.$2.bandwidth - bandwidth).abs() <=
                    (b.$2.bandwidth - bandwidth).abs()
                ? a
                : b,
          );
          chosenSet = nearest.$1;
          chosenId = nearest.$2.id;
        }
        for (final set in videos) {
          if (!identical(set, chosenSet)) {
            set.parent?.children.remove(set);
            continue;
          }
          for (final representation in _representationsOf(set)) {
            if (representation.getAttribute('id') != chosenId) {
              set.children.remove(representation);
            }
          }
        }
      }
    }
    // The manifest is served from loopback: relative segment URLs must
    // resolve against the provider's final address instead.
    final hasBase = root.childElements.any(
      (child) => child.name.local == 'BaseURL',
    );
    if (!hasBase) {
      root.children.insert(
        0,
        XmlElement(XmlName.parts('BaseURL'), [], [XmlText(base.toString())]),
      );
    }
    return document.toXmlString();
  }

  static XmlDocument _parse(String xml) {
    try {
      return XmlDocument.parse(xml);
    } on XmlException {
      throw const AppException('The provider returned an invalid manifest.');
    }
  }

  static List<XmlElement> _videoAdaptationSets(XmlElement root) => [
    for (final set in root.descendantElements.where(
      (element) => element.name.local == 'AdaptationSet',
    ))
      if (_isVideoSet(set)) set,
  ];

  static bool _isVideoSet(XmlElement set) {
    final contentType = set.getAttribute('contentType') ?? '';
    final mimeType = set.getAttribute('mimeType') ?? '';
    if (contentType == 'video' || mimeType.startsWith('video/')) return true;
    return _qualitiesOf(set).any((quality) => quality.width != null);
  }

  static List<XmlElement> _representationsOf(XmlElement set) => set
      .childElements
      .where((child) => child.name.local == 'Representation')
      .toList();

  static List<XmlElement> _representations(
    XmlDocument document, {
    required bool videoOnly,
  }) {
    final sets = _videoAdaptationSets(document.rootElement);
    if (videoOnly) {
      return [for (final set in sets) ..._representationsOf(set)];
    }
    return [
      for (final set in document.rootElement.descendantElements.where(
        (element) => element.name.local == 'AdaptationSet',
      ))
        ..._representationsOf(set),
    ];
  }

  static List<DashQuality> _qualitiesOf(XmlElement set) {
    final qualities = <DashQuality>[];
    for (final representation in _representationsOf(set)) {
      final bandwidth = int.tryParse(
        representation.getAttribute('bandwidth') ?? '',
      );
      if (bandwidth == null) continue;
      qualities.add(
        DashQuality(
          id: representation.getAttribute('id') ?? '',
          bandwidth: bandwidth,
          width: int.tryParse(representation.getAttribute('width') ?? ''),
          height: int.tryParse(representation.getAttribute('height') ?? ''),
          codecs: representation.getAttribute('codecs'),
        ),
      );
    }
    return qualities;
  }
}
