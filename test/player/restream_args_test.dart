import 'package:flutter_test/flutter_test.dart';
import 'package:denuczi_tv/features/player/application/clearkey_restream.dart';

void main() {
  final source = Uri.parse('https://media.example.org/live.mpd');

  group('RestreamArgs.build', () {
    test('passes a single key on stable ffmpeg builds', () {
      final args = RestreamArgs.build(
        source: source,
        headers: const {'User-Agent': 'DenucziTV/1.0'},
        keys: const {'aa': 'bb'},
        multiKey: false,
      );
      expect(args, containsAllInOrder(['-cenc_decryption_key', 'bb']));
      expect(args, isNot(contains('-cenc_decryption_keys')));
    });

    test('maps keys by KID when the build supports it', () {
      final args = RestreamArgs.build(
        source: source,
        headers: const {},
        keys: const {'kid1': 'key1', 'kid2': 'key2'},
        multiKey: true,
      );
      final index = args.indexOf('-cenc_decryption_keys');
      expect(index, isNonNegative);
      expect(args[index + 1], 'kid1=key1,kid2=key2');
      expect(args, isNot(contains('-cenc_decryption_key')));
    });

    test('every header ends with CRLF, including the last one', () {
      final args = RestreamArgs.build(
        source: source,
        headers: const {
          'User-Agent': 'Agent',
          'Origin': 'https://origin.example',
        },
        keys: const {'aa': 'bb'},
        multiKey: false,
      );
      final headers = args[args.indexOf('-headers') + 1];
      expect(
        headers,
        'User-Agent: Agent\r\nOrigin: https://origin.example\r\n',
      );
    });

    test('emits a continuous MPEG-TS on stdout for the given source', () {
      final args = RestreamArgs.build(
        source: source,
        headers: const {},
        keys: const {'aa': 'bb'},
        multiKey: false,
      );
      expect(args, containsAllInOrder(['-i', source.toString()]));
      expect(args, containsAllInOrder(['-c', 'copy', '-f', 'mpegts']));
      expect(args.last, 'pipe:1');
    });
  });
}
