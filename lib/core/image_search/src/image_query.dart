// Dart imports:
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

// Package imports:
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../configs/config/types.dart';
import '../../http/client/providers.dart';
import '../../multi_search/types.dart';
import '../../posts/post/types.dart';

/// Search engines shrink images far below this anyway.
const _kMaxSize = 640;

/// Where the image to search for comes from.
sealed class ImageSource {
  const ImageSource();
}

class FileImageSource extends ImageSource {
  const FileImageSource(this.path);

  final String path;
}

class PostImageSource extends ImageSource {
  const PostImageSource(this.post, this.auth);

  final Post post;
  final BooruConfigAuth auth;
}

/// A small copy to upload, and the MD5 of the original.
typedef ImageQuery = ({Uint8List image, String? md5});

class NotAnImageException implements Exception {
  const NotAnImageException();
}

/// Shrinks an image and drops everything but the pixels. Replaced in tests.
final imageShrinkerProvider = Provider<Future<Uint8List> Function(Uint8List)>(
  (_) => shrinkImage,
);

Future<Uint8List> shrinkImage(Uint8List bytes) async {
  ui.Codec? codec;
  try {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    codec = await ui.instantiateImageCodecWithSize(
      buffer,
      getTargetSize: (width, height) => switch ((width, height)) {
        _ when width <= _kMaxSize && height <= _kMaxSize => ui.TargetImageSize(
          width: width,
          height: height,
        ),
        _ when width >= height => const ui.TargetImageSize(width: _kMaxSize),
        _ => const ui.TargetImageSize(height: _kMaxSize),
      },
    );
    final image = (await codec.getNextFrame()).image;
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (data == null) throw const NotAnImageException();

    return data.buffer.asUint8List();
  } catch (_) {
    throw const NotAnImageException();
  } finally {
    codec?.dispose();
  }
}

final imageQueryProvider = FutureProvider.autoDispose
    .family<ImageQuery, ImageSource>((ref, source) async {
      final shrink = ref.watch(imageShrinkerProvider);

      switch (source) {
        case FileImageSource(:final path):
          final bytes = await File(path).readAsBytes();
          final image = await shrink(bytes);
          return (image: image, md5: md5.convert(bytes).toString());

        case PostImageSource(:final post, :final auth):
          final url = post.isVideo || post.sampleImageUrl.isEmpty
              ? post.thumbnailImageUrl
              : post.sampleImageUrl;
          final response = await ref
              .watch(defaultDioProvider(auth))
              .get<List<int>>(
                url,
                options: Options(
                  responseType: ResponseType.bytes,
                  headers: ref.watch(httpHeadersProvider(auth)),
                ),
              );
          final image = await shrink(
            Uint8List.fromList(response.data ?? const []),
          );
          return (image: image, md5: md5KeyOf(post));
      }
    });
