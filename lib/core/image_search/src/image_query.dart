// Dart imports:
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

// Package imports:
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

// Project imports:
import '../../configs/config/types.dart';
import '../../http/client/providers.dart';
import '../../multi_search/types.dart';
import '../../posts/post/types.dart';
import 'video_frames.dart';

/// Search engines shrink images far below this anyway.
const _kMaxSize = 640;

/// Where the image to search for comes from.
sealed class ImageSource {
  const ImageSource();
}

class FileImageSource extends ImageSource {
  const FileImageSource(this.path, {this.isCopy = false});

  /// An image or a video.
  final String path;

  /// Whether the file was only copied for the app, and can go once it's read.
  final bool isCopy;
}

/// A page or a file on the web. See `linkedMediaProvider`.
class LinkImageSource extends ImageSource {
  const LinkImageSource(this.link);

  final Uri link;
}

/// One picture or video on the web.
class RemoteImageSource extends ImageSource {
  const RemoteImageSource(
    this.url, {
    this.isVideo = false,
    this.thumbnailUrl,
    this.page,
  });

  final String url;
  final bool isVideo;
  final String? thumbnailUrl;

  /// The page that shows it, as some sites only serve files to their own.
  final Uri? page;
}

class PostImageSource extends ImageSource {
  const PostImageSource(this.post, this.auth);

  final Post post;
  final BooruConfigAuth auth;
}

/// Small copies to upload, and the MD5 of the original.
///
/// Images have one, videos a few frames, the best one first. There are none if
/// a video can't be decoded, which leaves the search by MD5.
typedef ImageQuery = ({List<Uint8List> images, String? md5});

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

/// Where videos are kept while their frames are read. Replaced in tests.
final videoDownloadDirectoryProvider = Provider<Future<Directory> Function()>(
  (_) =>
      () async => (await getTemporaryDirectory()).createTemp('search'),
);

final imageQueryProvider = FutureProvider.autoDispose
    .family<ImageQuery, ImageSource>((ref, source) async {
      final shrink = ref.watch(imageShrinkerProvider);

      Future<ImageQuery> readFile(File file, {required bool isCopy}) async {
        try {
          // Videos can be too big to read at once.
          final hash = await md5.bind(file.openRead()).first;
          final head = await file.openRead(0, 16).expand((e) => e).toList();
          final images = isVideoFile(head)
              ? await ref.read(videoFrameReaderProvider)(file.path)
              : [await shrink(await file.readAsBytes())];
          return (images: images, md5: hash.toString());
        } finally {
          if (isCopy) file.delete().ignore();
        }
      }

      Future<Uint8List> download(RemoteImageSource source, String url) async {
        final response = await ref
            .read(genericDioProvider)
            .get<List<int>>(
              url,
              options: Options(
                responseType: ResponseType.bytes,
                headers: {'Referer': ?source.page?.toString()},
              ),
            );
        return Uint8List.fromList(response.data ?? const []);
      }

      switch (source) {
        case FileImageSource(:final path, :final isCopy):
          return readFile(File(path), isCopy: isCopy);

        case LinkImageSource():
          // One of the things behind the link has to be picked first.
          throw ArgumentError.value(source, 'source');

        case RemoteImageSource(isVideo: true, :final url, :final thumbnailUrl):
          final directory = await ref.read(videoDownloadDirectoryProvider)();
          final file = File('${directory.path}/search_video');
          try {
            await ref.read(genericDioProvider).download(url, file.path);
            final query = await readFile(file, isCopy: false);
            if (query.images.isNotEmpty || thumbnailUrl == null) return query;

            final thumbnail = await shrink(
              await download(source, thumbnailUrl),
            );
            return (images: [thumbnail], md5: query.md5);
          } on DioException {
            if (thumbnailUrl == null) rethrow;
            final thumbnail = await shrink(
              await download(source, thumbnailUrl),
            );
            return (images: [thumbnail], md5: null);
          } finally {
            directory.delete(recursive: true).ignore();
          }

        case RemoteImageSource(:final url):
          final bytes = await download(source, url);
          return (
            images: [await shrink(bytes)],
            md5: md5.convert(bytes).toString(),
          );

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
          return (images: [image], md5: md5KeyOf(post));
      }
    });
