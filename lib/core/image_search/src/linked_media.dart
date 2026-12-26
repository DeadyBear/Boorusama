// Package imports:
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:html/parser.dart' as html;

// Project imports:
import '../../http/client/providers.dart';
import 'image_query.dart';

/// A public service that reads posts, as their own pages need an app or a
/// login: https://docs.fxembed.com/api/introduction
const _kTwitterApi = 'https://api.fxtwitter.com/2/status';
const _kBlueskyApi = 'https://api.fxbsky.app/2/status';

const _twitterHosts = {
  'x.com',
  'twitter.com',
  'fxtwitter.com',
  'fixupx.com',
  'vxtwitter.com',
  'fixvx.com',
};

class NoLinkedMediaException implements Exception {
  const NoLinkedMediaException();
}

/// The first link in a shared text.
Uri? findLink(String? text) {
  final match = RegExp(r'https?://[^\s<>"]+').firstMatch(text ?? '')?.group(0);
  // Links at the end of a sentence.
  final uri = Uri.tryParse(
    match?.replaceFirst(RegExp(r'[.,;:!?)]+$'), '') ?? '',
  );

  return uri != null && uri.host.isNotEmpty ? uri : null;
}

/// The pictures and videos behind a link.
final linkedMediaProvider = FutureProvider.autoDispose
    .family<List<RemoteImageSource>, LinkImageSource>((ref, source) async {
      final media = await _resolve(
        ref.watch(genericDioProvider),
        source.link,
      ).timeout(const Duration(seconds: 30));
      if (media.isEmpty) throw const NoLinkedMediaException();

      return media;
    });

Future<List<RemoteImageSource>> _resolve(Dio dio, Uri link) async {
  if (_postApiOf(link) case final api?) return _readPost(dio, api);

  final response = await dio.get<ResponseBody>(
    link.toString(),
    options: Options(responseType: ResponseType.stream),
  );
  final body = response.data;
  final type = response.headers.value(Headers.contentTypeHeader) ?? '';

  if (type.startsWith('image/') || type.startsWith('video/')) {
    // Read again in full once it's searched for.
    body?.stream.listen((_) {}).cancel().ignore();
    return [
      RemoteImageSource(link.toString(), isVideo: type.startsWith('video/')),
    ];
  }

  // Short links lead to other sites.
  if (_postApiOf(response.realUri) case final api?) {
    body?.stream.listen((_) {}).cancel().ignore();
    return _readPost(dio, api);
  }
  if (body == null || !type.contains('html')) return const [];

  return findPreview(await _readStart(body), response.realUri);
}

Uri? _postApiOf(Uri link) {
  final host = link.host.toLowerCase().replaceFirst(
    RegExp(r'^(www|mobile|m)\.'),
    '',
  );

  if (_twitterHosts.contains(host)) {
    final id = RegExp(r'/status(?:es)?/(\d+)').firstMatch(link.path)?.group(1);
    return id != null ? Uri.parse('$_kTwitterApi/$id') : null;
  }

  return switch (link.pathSegments) {
    ['profile', final user, 'post', final id, ...]
        when host == 'bsky.app' || host == 'fxbsky.app' =>
      Uri.parse('$_kBlueskyApi/$user/$id'),
    _ => null,
  };
}

Future<List<RemoteImageSource>> _readPost(Dio dio, Uri api) async {
  try {
    final response = await dio.getUri<dynamic>(api);
    return parsePost(response.data);
  } on DioException catch (e) {
    // Deleted and private posts.
    if (e.response?.statusCode case 401 || 403 || 404) return const [];
    rethrow;
  }
}

List<RemoteImageSource> parsePost(Object? data) {
  final post = switch (data) {
    {'status': final Map status} => status,
    _ => null,
  };
  if (post == null) return const [];

  final own = _mediaOf(post);
  // People also share posts that quote the picture.
  return own.isNotEmpty ? own : _mediaOf(post['quote']);
}

List<RemoteImageSource> _mediaOf(Object? post) {
  final media = switch (post) {
    {'media': final Map media} => media,
    _ => const <String, dynamic>{},
  };
  final photos = media['photos'];
  final videos = media['videos'];

  return [
    if (photos is List)
      for (final photo in photos)
        if (photo case {'url': final String url})
          RemoteImageSource(_originalOf(url), thumbnailUrl: url),
    if (videos is List)
      for (final video in videos)
        if (video case {'url': final String url})
          RemoteImageSource(
            url,
            isVideo: true,
            thumbnailUrl: switch (video['thumbnail_url']) {
              final String thumbnail => thumbnail,
              _ => null,
            },
          ),
  ];
}

/// The file as it was posted, which other sites often have unchanged.
String _originalOf(String url) {
  final uri = Uri.parse(url);
  if (uri.host != 'pbs.twimg.com') return url;

  return uri
      .replace(queryParameters: {...uri.queryParameters, 'name': 'orig'})
      .toString();
}

/// The start of a page, where the preview is declared.
Future<String> _readStart(ResponseBody body) async {
  const limit = 512 * 1024;
  final bytes = <int>[];
  await for (final chunk in body.stream) {
    bytes.addAll(chunk);
    if (bytes.length >= limit) break;
  }

  // Only addresses matter here, and those are plain ASCII.
  return String.fromCharCodes(bytes);
}

/// The picture a page shows when it's shared.
List<RemoteImageSource> findPreview(String page, Uri address) {
  final metas = html.parse(page).getElementsByTagName('meta');
  for (final name in const [
    'og:image:secure_url',
    'og:image',
    'og:image:url',
    'twitter:image',
    'twitter:image:src',
  ]) {
    for (final meta in metas) {
      final key = meta.attributes['property'] ?? meta.attributes['name'];
      final content = meta.attributes['content']?.trim() ?? '';
      if (key != name || content.isEmpty) continue;

      final uri = Uri.tryParse(content);
      if (uri == null) continue;
      final resolved = address.resolveUri(uri);
      if (resolved.isScheme('http') || resolved.isScheme('https')) {
        return [RemoteImageSource('$resolved', page: address)];
      }
    }
  }

  return const [];
}
