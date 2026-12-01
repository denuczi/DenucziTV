import 'dart:io';

import 'package:denuczi_tv/core/errors/app_exception.dart';
import 'package:denuczi_tv/features/player/domain/ffmpeg_runtime.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final separator = Platform.pathSeparator;
  final binary = Platform.isWindows ? 'ffmpeg.exe' : 'ffmpeg';
  final bundled = '${separator}app$separator$binary';
  final configured = '${separator}opt${separator}custom$separator$binary';
  final onPath =
      '${separator}usr${separator}local${separator}bin'
      '$separator$binary';

  group('FfmpegLocator', () {
    test('prefers an explicitly configured runtime', () {
      final locator = FfmpegLocator(
        environment: {
          'DENUCZI_FFMPEG': configured,
          'PATH': '${separator}usr${separator}local${separator}bin',
        },
        executableDirectory: '${separator}app',
        exists: (path) => path == configured || path == bundled,
      );

      expect(locator.locate(), configured);
    });

    test('fails instead of silently ignoring a missing configured runtime', () {
      final locator = FfmpegLocator(
        environment: {'DENUCZI_FFMPEG': configured, 'PATH': ''},
        executableDirectory: '${separator}app',
        exists: (path) => path == bundled,
      );

      expect(locator.locate, throwsA(isA<AppException>()));
    });

    test('ignores a blank configured runtime', () {
      final locator = FfmpegLocator(
        environment: {'DENUCZI_FFMPEG': '   ', 'PATH': ''},
        executableDirectory: '${separator}app',
        exists: (path) => path == bundled,
      );

      expect(locator.locate(), bundled);
    });

    test('keeps the bundled runtime as the default', () {
      final locator = FfmpegLocator(
        environment: const {'PATH': ''},
        executableDirectory: '${separator}app',
        exists: (path) => path == bundled,
      );

      expect(locator.locate(), bundled);
    });

    test('keeps the PATH fallback when no bundled runtime exists', () {
      final locator = FfmpegLocator(
        environment: {
          'PATH': '${separator}usr${separator}local${separator}bin',
        },
        executableDirectory: '${separator}app',
        exists: (path) => path == onPath,
      );

      expect(locator.locate(), onPath);
    });
  });
}
