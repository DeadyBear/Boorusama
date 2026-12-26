// Dart imports:
import 'dart:async';
import 'dart:math';

// Flutter imports:
import 'package:flutter/foundation.dart';

// Package imports:
import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:foundation/foundation.dart';

// Project imports:
import '../../../foundation/loggers.dart';
import '../../boorus/engine/providers.dart';
import '../../configs/config/types.dart';
import '../../configs/manage/providers.dart';
import '../../errors/types.dart';
import '../../multi_search/providers.dart';
import '../../multi_search/types.dart';
import '../../posts/post/providers.dart';
import '../../posts/post/types.dart';
import 'image_match.dart';
import 'image_query.dart';
import 'saucenao.dart';

/// Matches to look up on the other sites, which takes a request per site.
const _kMaxSpread = 5;
const _kMinSpreadSimilarity = 60.0;
const _kTimeout = Duration(seconds: 45);

enum ImageSearchStatus {
  searching,
  done,

  /// Needs a login or a key.
  notSetUp,

  /// The login or the key was refused.
  refused,
  limitReached,

  /// No frame of the video could be read.
  unreadable,
  failed,
}

typedef ImageSearchReport = ({ImageSearchStatus status, int count});

/// A result on a site the app can't show.
typedef ImageSourceLink = ({
  double similarity,
  String url,
  String? title,
  String? author,
});

const kSauceNaoName = 'SauceNAO';

/// Finds an image on the user's sites, by MD5 and by how it looks.
class ImageSearchSession {
  ImageSearchSession(this._ref, this.query);

  final Ref _ref;
  final ImageQuery query;

  /// How each search engine did, by name.
  final reports = ValueNotifier<Map<String, ImageSearchReport>>({});
  final links = ValueNotifier<List<ImageSourceLink>>([]);

  final _similarity = <int, double>{};
  final _exact = <int>{};
  final _items = <String, MultiSearchPost>{};
  var _disposed = false;

  /// From 0 to 100, or null for the exact same file.
  double? similarityOf(MultiSearchPost post) => _similarity[post.id];

  late final List<BooruConfig> _profiles = _ref
      .read(booruConfigProvider)
      .toList();

  /// Sites with their own search by image, whether or not they are picked for
  /// multi-search.
  late final List<BooruConfig> _engines = [
    for (final group in _profiles.groupListsBy((e) => _hostOf(e.url)).values)
      // Prefer a profile that is logged in.
      ?group
          .where(_hasImageSearch)
          .sortedBy<num>((e) => _canSearch(e) ? 0 : 1)
          .firstOrNull,
  ];

  late final List<BooruConfig> _sites = {
    for (final site in [..._ref.read(multiSearchSitesProvider), ..._engines])
      site.id: site,
  }.values.toList();

  PostsOrErrorCore<MultiSearchPost> fetch(int page) => TaskEither(() async {
    if (page > 1) return Either.of(const PostResult(posts: [], total: null));

    // The grid asks for the first page while building.
    await Future<void>.value();
    _items.clear();
    _similarity.clear();
    _exact.clear();
    if (!_disposed) links.value = const [];

    await Future.wait([
      _findExact(),
      for (final site in _engines) _searchSite(site),
      _searchSauceNao(),
    ]);

    final posts = _items.values.sortedBy<num>(
      (e) => -(_similarity[e.id] ?? 101),
    );
    unawaited(_findCopies(posts));

    return Either<BooruError, PostResult<MultiSearchPost>>.of(
      PostResult(posts: posts, total: posts.length),
    );
  });

  /// The same file on any site, even one without a search by image.
  Future<void> _findExact() async {
    final md5 = query.md5;
    if (md5 == null) return;

    final actions = _ref.read(multiSearchActionsProvider);
    await Future.wait([
      for (final site in _sites)
        actions.findByMd5(site, md5).then((post) {
          if (post != null) _add((site: site, post: post), similarity: null);
        }),
    ]);
  }

  Future<void> _searchSite(BooruConfig site) => _run(site.name, () async {
    if (!_canSearch(site)) return null;

    final repo = _ref
        .read(booruEngineRegistryProvider)
        .getRepository(site.auth.booruType);
    if (repo == null) return null;

    final found = <int>{};
    for (final (i, image) in query.images.indexed) {
      final List<ImageMatch> matches;
      try {
        matches = await repo.searchByImage(_ref, site.auth, image);
      } catch (e) {
        // Keep what the earlier frames of a video found.
        if (i == 0) rethrow;
        _logError('A frame failed on ${site.name}', e);
        break;
      }
      for (final match in matches) {
        found.add(match.post.id);
        _add((site: site, post: match.post), similarity: match.similarity);
      }
    }

    return found.length;
  });

  Future<void> _searchSauceNao() => _run(kSauceNaoName, () async {
    final key = _ref.read(sauceNaoKeyProvider);
    if (key == null) return null;

    final results = await searchSauceNao(
      _ref.read(sauceNaoDioProvider),
      apiKey: key,
      // Searches are limited, so a video only uses one.
      image: query.images.first,
    );
    final others = <ImageSourceLink>[];

    await Future.wait([
      for (final result in results)
        _loadPost(result).then((found) {
          if (found || result.urls.isEmpty) return;
          others.add((
            similarity: result.similarity,
            url: result.urls.first,
            title: result.title,
            author: result.author,
          ));
        }),
    ]);
    if (!_disposed) {
      links.value = others.sortedBy<num>((e) => -e.similarity);
    }

    return results.length;
  });

  /// Loads a result from the user's own site, if there is a profile for it.
  Future<bool> _loadPost(SauceNaoResult result) async {
    for (final MapEntry(key: host, value: id) in result.postIds.entries) {
      final site = _sites.firstWhereOrNull((e) => _hostOf(e.url) == host);
      if (site == null) continue;

      try {
        final loaded = await _ref
            .read(postRepoProvider(site.search))
            .getPost(NumericPostId(id))
            .run()
            .timeout(_kTimeout);
        final post = loaded.fold((_) => null, (post) => post);
        if (post == null) continue;

        _add((site: site, post: post), similarity: result.similarity);
        return true;
      } catch (e) {
        _logError('Could not load a result from ${site.name}', e);
      }
    }

    return false;
  }

  /// Runs a search engine. A count of null means it isn't set up.
  Future<void> _run(String name, Future<int?> Function() search) async {
    if (query.images.isEmpty) {
      _report(name, ImageSearchStatus.unreadable);
      return;
    }

    _report(name, ImageSearchStatus.searching);
    try {
      final count = await search().timeout(_kTimeout);
      _report(
        name,
        count == null ? ImageSearchStatus.notSetUp : ImageSearchStatus.done,
        count: count ?? 0,
      );
    } catch (e) {
      _logError('$name failed', e);
      _report(name, switch (e) {
        SauceNaoException(problem: SauceNaoProblem.invalidKey) ||
        ServerError(httpStatusCode: 401 || 403) => ImageSearchStatus.refused,
        SauceNaoException(problem: SauceNaoProblem.limitReached) ||
        ServerError(httpStatusCode: 429) => ImageSearchStatus.limitReached,
        _ => ImageSearchStatus.failed,
      });
    }
  }

  void _report(String name, ImageSearchStatus status, {int count = 0}) {
    if (_disposed) return;
    reports.value = {
      ...reports.value,
      name: (status: status, count: count),
    };
  }

  void _add(PostCopy copy, {required double? similarity}) {
    final md5 = md5KeyOf(copy.post);
    final key = md5 ?? '${copy.site.id}:${copy.post.id}';
    final exact = similarity == null || (md5 != null && md5 == query.md5);

    final item = _items.putIfAbsent(
      key,
      () => MultiSearchPost(
        id: -(_items.length + 1),
        primary: copy,
        sites: _sites,
      ),
    )..copies.add(copy);

    final known = _similarity[item.id];
    if (exact) {
      _exact.add(item.id);
      _similarity.remove(item.id);
    } else if (!_exact.contains(item.id)) {
      _similarity[item.id] = max(known ?? 0, similarity);
    }
  }

  /// Finds the best matches on the other sites too, after they are shown.
  Future<void> _findCopies(List<MultiSearchPost> posts) async {
    if (_disposed) return;

    final actions = _ref.read(multiSearchActionsProvider);
    final best = posts
        .where((e) => (_similarity[e.id] ?? 100) >= _kMinSpreadSimilarity)
        .take(_kMaxSpread);

    for (final post in best) {
      if (_disposed) return;
      await actions.findCopies(post);
    }
  }

  bool _hasImageSearch(BooruConfig site) =>
      _ref
          .read(booruEngineRegistryProvider)
          .getRepository(site.auth.booruType)
          ?.canSearchByImage(site.auth) !=
      null;

  bool _canSearch(BooruConfig site) =>
      _ref
          .read(booruEngineRegistryProvider)
          .getRepository(site.auth.booruType)
          ?.canSearchByImage(site.auth) ??
      false;

  String _hostOf(String url) => Uri.tryParse(url)?.host ?? url;

  void _logError(String message, Object error) => _ref
      .read(loggerProvider)
      .error('ImageSearch', '$message: ${error.runtimeType}');

  void dispose() {
    _disposed = true;
    reports.dispose();
    links.dispose();
  }
}

final imageSearchSessionProvider = FutureProvider.autoDispose
    .family<ImageSearchSession, ImageSource>((ref, source) async {
      // Search again once a key is added.
      ref.watch(sauceNaoKeyProvider);
      final query = await ref.watch(imageQueryProvider(source).future);
      final session = ImageSearchSession(ref, query);
      ref.onDispose(session.dispose);

      return session;
    });
