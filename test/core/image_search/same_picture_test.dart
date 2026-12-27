// Dart imports:
import 'dart:typed_data';
import 'dart:ui' as ui;

// Package imports:
import 'package:flutter_test/flutter_test.dart';

// Project imports:
import 'package:boorusama/core/image_search/src/same_picture.dart';

void main() {
  testWidgets('tells sizes of a picture from versions of it', (tester) async {
    await tester.runAsync(() async {
      final small = await _draw(400, 600);
      final big = await _draw(480, 720);

      expect(await isSamePicture(small, big), isTrue);
      expect(await isSamePicture(small, small), isTrue);
      // Such as a word added in a corner.
      expect(
        await isSamePicture(small, await _draw(480, 720, extra: true)),
        isFalse,
      );
      // Such as another color scheme.
      expect(
        await isSamePicture(small, await _draw(480, 720, tint: 12)),
        isFalse,
      );
    });
  });
}

/// A picture with soft and hard edges, the same at every size.
Future<Uint8List> _draw(
  int width,
  int height, {
  bool extra = false,
  int tint = 0,
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder)..scale(width / 100, height / 100);
  void rect(ui.Rect area, ui.Color color) =>
      canvas.drawRect(area, ui.Paint()..color = color);

  rect(
    const ui.Rect.fromLTWH(0, 0, 100, 100),
    ui.Color.fromARGB(255, 90 + tint, 140 + tint, 200),
  );
  canvas.drawOval(
    const ui.Rect.fromLTWH(20, 15, 55, 60),
    ui.Paint()..color = ui.Color.fromARGB(255, 240, 200 - tint, 170),
  );
  rect(
    const ui.Rect.fromLTWH(30, 70, 45, 22),
    ui.Color.fromARGB(255, 60 + tint, 30, 40 + tint),
  );
  if (extra) {
    rect(
      const ui.Rect.fromLTWH(84, 90, 8, 4),
      const ui.Color.fromARGB(255, 255, 255, 255),
    );
  }

  final image = await recorder.endRecording().toImage(width, height);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}
