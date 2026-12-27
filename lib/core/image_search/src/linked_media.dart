// Package imports:
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:html/parser.dart' as html;

// Project imports:
import '../../boorus/engine/providers.dart';
import '../../configs/config/types.dart';
import '../../configs/manage/providers.dart';
import '../../http/client/providers.dart';
import 'image_query.dart';

/// A public service that reads posts, as their own pages need an app or a
/// login: https://docs.fxembed.com/api/introduction
const _kTwitterApi = 'https://api.fxtwitter.com/2/status';

/// Also reads sensitive posts, which X hides from the first one:
/// https://github.com/dylanpdx/BetterTwitFix/blob/main/api.md
const _kTwitterFallbackApi = 'https://api.vxtwitter.com/Twitter/status';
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

/// A link the user typed or pasted, where `https://` can be left out.
Uri? readTypedLink(String text) {
  final trimmed = text.trim();

  return findLink(trimmed) ??
      (RegExp(r'^[\w-]+(\.[\w-]+)+(:\d+)?(/\S*)?$').hasMatch(trimmed)
          ? findLink('https://$trimmed')
          : null);
}

/// The pictures and videos behind a link.
final linkedMediaProvider = FutureProvider.autoDispose
    .family<List<RemoteImageSource>, LinkImageSource>((ref, source) async {
      final media = await _LinkReader(
        ref.watch(genericDioProvider),
        readWithSite: (link) => _readWithSite(ref, link),
      ).read(source.link).timeout(const Duration(seconds: 45));
      if (media.isEmpty) throw const NoLinkedMediaException();

      return media;
    });

/// Asks a site the user is logged in to, as Danbooru can read many others for
/// its uploaders.
Future<List<RemoteImageSource>> _readWithSite(Ref ref, Uri link) async {
  final registry = ref.read(booruEngineRegistryProvider);

  for (final site in ref.read(booruConfigProvider)) {
    final repo = registry.getRepository(site.auth.booruType);
    if (repo == null || !(repo.canSearchByImage(site.auth) ?? false)) continue;

    final urls = await repo.imagesBehind(ref, site.auth, link);
    if (urls.isEmpty) continue;

    return [
      for (final url in urls)
        RemoteImageSource(
          _originalOf(url),
          isVideo: _isVideo(url),
          thumbnailUrl: _isVideo(url) ? null : url,
          page: link,
        ),
    ];
  }

  return const [];
}

bool _isVideo(String url) => RegExp(
  r'\.(mp4|webm)$',
  caseSensitive: false,
).hasMatch(Uri.parse(url).path);

typedef _Reader = Future<List<RemoteImageSource>> Function();

class _LinkReader {
  const _LinkReader(this._dio, {required this.readWithSite});

  final Dio _dio;
  final Future<List<RemoteImageSource>> Function(Uri link) readWithSite;

  Future<List<RemoteImageSource>> read(Uri link) async {
    if (_postReadersOf(link) case final readers?) return _firstOf(readers);

    // Its preview is cropped, and missing for adult works.
    final isPixiv = _hostOf(link) == 'pixiv.net';

    return _firstOf([
      if (isPixiv) () => readWithSite(link),
      () => _readPage(link),
      if (!isPixiv) () => readWithSite(link),
    ]);
  }

  /// The first answer with a picture. Only fails if every reader did.
  Future<List<RemoteImageSource>> _firstOf(List<_Reader> readers) async {
    Object? error;
    var answered = false;

    for (final read in readers) {
      try {
        final media = await read();
        if (media.isNotEmpty) return media;
        answered = true;
      } catch (e) {
        error = e;
      }
    }
    if (!answered && error != null) throw error;

    return const [];
  }

  /// How to read a post on a site that needs more than its page.
  List<_Reader>? _postReadersOf(Uri link) {
    final host = _hostOf(link);

    if (_twitterHosts.contains(host)) {
      final id = RegExp(r'/status(?:es)?/(\d+)')
          .firstMatch(link.path)
          ?.group(1);
      if (id == null) return null;

      return [
        () => _readPost('$_kTwitterApi/$id', parsePost),
        () => _readPost('$_kTwitterFallbackApi/$id', parseFallbackPost),
        () => readWithSite(Uri.https('x.com', '/i/status/$id')),
      ];
    }

    return switch (link.pathSegments) {
      ['profile', final user, 'post', final id, ...]
          when host == 'bsky.app' || host == 'fxbsky.app' =>
        [
          () => _readPost('$_kBlueskyApi/$user/$id', parsePost),
          () => readWithSite(link),
        ],
      _ => null,
    };
  }

  Future<List<RemoteImageSource>> _readPost(
    String api,
    List<RemoteImageSource> Function(Object? data) parse,
  ) async {
    try {
      final response = await _dio.get<dynamic>(
        api,
        options: Options(receiveTimeout: const Duration(seconds: 12)),
      );
      return parse(response.data);
    } on DioException catch (e) {
      // Deleted, private and sensitive posts.
      if (e.response?.statusCode case 401 || 403 || 404) return const [];
      rethrow;
    }
  }

  Future<List<RemoteImageSource>> _readPage(Uri link) async {
    final response = await _dio.get<ResponseBody>(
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
    if (_postReadersOf(response.realUri) case final readers?) {
      body?.stream.listen((_) {}).cancel().ignore();
      return _firstOf(readers);
    }
    if (body == null || !type.contains('html')) return const [];

    return findPreview(await _readStart(body), response.realUri);
  }
}

String _hostOf(Uri link) => link.host.toLowerCase().replaceFirst(
  RegExp(r'^(www|mobile|m)\.'),
  '',
);

/// Reads the answer of the fallback, which has its own format.
List<RemoteImageSource> parseFallbackPost(Object? data) {
  if (data is! Map) return const [];

  final media = [
    if (data['media_extended'] case final List items)
      for (final item in items)
        if (item case {'url': final String url})
          RemoteImageSource(
            _originalOf(url),
            // GIFs are videos there.
            isVideo: item['type'] != 'image',
            thumbnailUrl: switch (item['thumbnail_url']) {
              final String thumbnail => thumbnail,
              _ => null,
            },
          ),
  ];

  // People also share posts that quote the picture.
  return media.isNotEmpty ? media : parseFallbackPost(data['qrt']);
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
