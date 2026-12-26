// Dart imports:
import 'dart:typed_data';

// Flutter imports:
import 'package:flutter/services.dart';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../../foundation/platform.dart';

const _kFrameCount = 4;
const _kMaxSize = 640;
const _channel = MethodChannel('video_frames');

typedef VideoFrameReader = Future<List<Uint8List>> Function(String path);

/// Reads a few frames across a video, the first one first. Empty if it can't be
/// decoded. Replaced in tests.
final videoFrameReaderProvider = Provider<VideoFrameReader>((ref) {
  if (!ref.watch(appPlatformProvider).isAndroid) return (_) async => const [];

  return (path) async {
    try {
      final frames = await _channel.invokeListMethod<Uint8List>('read', {
        'path': path,
        'count': _kFrameCount,
        'maxSize': _kMaxSize,
      });
      return frames ?? const [];
    } on PlatformException {
      return const [];
    }
  };
});

/// Tells videos by their first bytes, as shared files can have any name.
bool isVideoFile(List<int> head) {
  bool has(int offset, String text) =>
      head.length >= offset + text.length &&
      String.fromCharCodes(
            head.sublist(offset, offset + text.length),
          ) ==
          text;

  // MP4 and MOV. AVIF and HEIC images use the same container.
  if (has(4, 'ftyp')) {
    return !const [
      'avif',
      'avis',
      'heic',
      'heix',
      'heif',
      'mif1',
      'msf1',
    ].any((brand) => has(8, brand));
  }

  return switch (head) {
    // WebM and MKV.
    [0x1A, 0x45, 0xDF, 0xA3, ...] => true,
    _ => has(0, 'RIFF') && has(8, 'AVI '),
  };
}
