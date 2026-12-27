// Dart imports:
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';

const _kGrid = 32;
const _kMaxAverage = 4.0;
const _kMaxCell = 20.0;

/// Whether two pictures only differ in size and quality. Replaced in tests.
final samePictureProvider =
    Provider<Future<bool> Function(Uint8List a, Uint8List b)>(
      (_) => isSamePicture,
    );

/// Compares small areas on their own, as other versions of a picture often
/// only differ in a detail, such as text or clothes.
Future<bool> isSamePicture(Uint8List a, Uint8List b) async {
  final first = await _averageColors(a);
  final second = await _averageColors(b);

  var total = 0.0;
  for (var i = 0; i < first.length; i++) {
    final difference = (first[i] - second[i]).abs();
    if (difference > _kMaxCell) return false;
    total += difference;
  }
  return total / first.length <= _kMaxAverage;
}

/// Red, green and blue of each area.
Future<Float64List> _averageColors(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final ui.Image image;
  try {
    image = (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
  final (width, height) = (image.width, image.height);
  final data = await image.toByteData();
  image.dispose();
  if (data == null) throw const FormatException('No pixels');

  final pixels = data.buffer.asUint8List();
  final sums = Float64List(_kGrid * _kGrid * 3);
  final counts = Int32List(_kGrid * _kGrid);
  for (var y = 0, i = 0; y < height; y++) {
    final row = y * _kGrid ~/ height * _kGrid;
    for (var x = 0; x < width; x++, i += 4) {
      final cell = row + x * _kGrid ~/ width;
      counts[cell]++;
      sums[cell * 3] += pixels[i];
      sums[cell * 3 + 1] += pixels[i + 1];
      sums[cell * 3 + 2] += pixels[i + 2];
    }
  }
  for (var i = 0; i < sums.length; i++) {
    sums[i] /= max(1, counts[i ~/ 3]);
  }
  return sums;
}
