import 'package:flutter_test/flutter_test.dart';
import 'package:denuczi_tv/features/player/domain/dash_manifest.dart';

const manifest = '''
<MPD xmlns="urn:mpeg:dash:schema:mpd:2011" xmlns:cenc="urn:mpeg:cenc:2013" type="dynamic">
  <Period>
    <AdaptationSet contentType="audio" mimeType="audio/mp4" lang="es">
      <Representation id="audio1" bandwidth="128000" codecs="mp4a.40.2"/>
    </AdaptationSet>
    <AdaptationSet contentType="video" mimeType="video/mp4">
      <ContentProtection schemeIdUri="urn:mpeg:dash:mp4protection:2011" value="cenc" cenc:default_KID="71133ea8-e194-1323-a21a-cb5090c5c469"/>
      <SegmentTemplate initialization="init-\$RepresentationID\$.mp4" media="seg-\$RepresentationID\$-\$Time\$.mp4"/>
      <Representation id="v240" bandwidth="400000" width="416" height="240" codecs="avc1.4d401e"/>
      <Representation id="v720" bandwidth="1500000" width="1280" height="720" codecs="avc1.4d401f"/>
      <Representation id="v1080" bandwidth="3000000" width="1920" height="1080" codecs="avc1.640028"/>
    </AdaptationSet>
  </Period>
</MPD>
''';

void main() {
  group('DashManifestFilter.videoQualities', () {
    test('lists video renditions from every adaptation set, highest first', () {
      final qualities = DashManifestFilter.videoQualities(manifest);
      expect(qualities.map((q) => q.id), ['v1080', 'v720', 'v240']);
      expect(qualities.first.height, 1080);
      expect(qualities.first.codecs, 'avc1.640028');
    });
  });

  group('DashManifestFilter.apply', () {
    test('keeps the highest rendition when no bandwidth is requested', () {
      final rewritten = DashManifestFilter.apply(
        manifest,
        base: Uri.parse('https://cdn.example.net/signed/live.mpd'),
      );
      expect(rewritten, contains('v1080'));
      expect(rewritten, isNot(contains('id="v720"')));
      expect(rewritten, isNot(contains('id="v240"')));
      // Audio and protection survive the rewrite.
      expect(rewritten, contains('id="audio1"'));
      expect(rewritten, contains('cenc:default_KID'));
    });

    test('keeps the rendition nearest to the requested bandwidth', () {
      final rewritten = DashManifestFilter.apply(
        manifest,
        base: Uri.parse('https://cdn.example.net/signed/live.mpd'),
        bandwidth: 1000000,
      );
      expect(rewritten, contains('id="v720"'));
      expect(rewritten, isNot(contains('id="v1080"')));
      expect(rewritten, isNot(contains('id="v240"')));
    });

    test('points relative segment URLs at the final manifest address', () {
      final rewritten = DashManifestFilter.apply(
        manifest,
        base: Uri.parse('https://cdn.example.net/signed/live.mpd'),
      );
      expect(
        rewritten,
        contains('<BaseURL>https://cdn.example.net/signed/live.mpd</BaseURL>'),
      );
      expect(rewritten, contains('seg-\$RepresentationID\$-\$Time\$.mp4'));
      // The rewritten document must still parse.
      expect(
        () => DashManifestFilter.videoQualities(rewritten),
        returnsNormally,
      );
    });
  });
}
