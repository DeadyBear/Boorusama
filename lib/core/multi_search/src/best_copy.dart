// Dart imports:
import 'dart:async';
import 'dart:typed_data';

// Package imports:
import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../../foundation/loggers.dart';
import '../../boorus/engine/providers.dart';
import '../../cache/providers.dart';
import '../../configs/config/types.dart';
import '../../configs/manage/providers.dart';
import '../../downloads/downloader/types.dart';
import '../../image_search/providers.dart';
import '../../posts/post/types.dart';
import '../../settings/providers.dart';
import 'multi_search_post.dart';

const kFindBiggerCopiesKey = 'find_bigger_copies';

/// Similar pictures are checked again, so this doesn't have to be strict.
const _kMinSimilarity = 70.0;
const _kSampleWidth = 850;
const _kMinGrowth = 1.1;
const _kMaxShapeDifference = 0.01;
const _kMaxCandidates = 3;
const _kTimeout = Duration(seconds: 25);

/// Sites that keep failing are left alone for a while.
const _kMaxFailures = 3;
const _kRest = Duration(minutes: 10);

/// Whether downloads look for a bigger copy of the image first.
final findBiggerCopiesProvider =
    NotifierProvider<FindBiggerCopiesNotifier, bool>(
      FindBiggerCopiesNotifier.new,
    );

class FindBiggerCopiesNotifier extends Notifier<bool> {
  @override
  bool build() =>
      ref.watch(miscDataStoreProvider).get(kFindBiggerCopiesKey) != 'false';

  Future<void> set({required bool enabled}) {
    state = enabled;
    return ref
        .read(miscDataStoreProvider)
        .put(kFindBiggerCopiesKey, '$enabled');
  }
}

final bestCopyFinderProvider = Provider<BestCopyFinder>(BestCopyFinder.new);

/// Picks the copy of an image to download.
class BestCopyFinder {
  BestCopyFinder(this._ref);

  final Ref _ref;
  var _failures = 0;
  DateTime? _restUntil;

  /// Whether [find] would search, which takes a few seconds.
  bool canSearch(MultiSearchPost post) =>
      _wantsOriginal &&
      _ref.read(findBiggerCopiesProvider) &&
      !post.isVideo &&
      !post.isAnimated &&
      post.width > 0 &&
      post.height > 0 &&
      !(_restUntil?.isAfter(DateTime.now()) ?? false) &&
      _engines.isNotEmpty;

  bool get _wantsOriginal =>
      _ref.read(settingsProvider).downloadQuality == DownloadQuality.original;

  /// The shown copy, or one on another site that has the original file.
  PostCopy knownBest(MultiSearchPost post) {
    if (!_wantsOriginal || _hasOriginal(post.primary.post)) return post.primary;

    return post.copies.all.firstWhereOrNull((e) => _hasOriginal(e.post)) ??
        post.primary;
  }

  /// Sites that keep the original to themselves give the sample instead. For
  /// small images both are the same.
  bool _hasOriginal(Post post) =>
      post.originalImageUrl.isNotEmpty &&
      (post.isVideo ||
          post.originalImageUrl != post.sampleImageUrl ||
          post.width <= _kSampleWidth ||
          post.sampleImageUrl.isEmpty);

  /// Looks for the same picture in a bigger size. Never fails.
  Future<PostCopy> find(MultiSearchPost post) async {
    final known = knownBest(post);
    if (!canSearch(post)) return known;

    try {
      final bigger = await _search(known).timeout(_kTimeout);
      _failures = 0;
      return bigger ?? known;
    } catch (e) {
      _ref
          .read(loggerProvider)
          .error('BestCopy', 'Search failed: ${e.runtimeType}');
      if (++_failures >= _kMaxFailures) {
        _failures = 0;
        _restUntil = DateTime.now().add(_kRest);
      }
      return known;
    }
  }

  Future<PostCopy?> _search(PostCopy known) async {
    final image = await _load(known);
    if (image == null) return null;

    final matches = <PostCopy>[];
    for (final site in _engines) {
      final found = await _ref
          .read(booruEngineRegistryProvider)
          .getRepository(site.auth.booruType)!
          .searchByImage(_ref, site.auth, image);
      matches.addAll([
        for (final match in found)
          if (match.similarity >= _kMinSimilarity &&
              _isBigger(match.post, known.post))
            (site: site, post: match.post),
      ]);
    }

    final candidates = matches
        .sortedBy<num>((e) => -e.post.width * e.post.height)
        .take(_kMaxCandidates);
    for (final candidate in candidates) {
      final other = await _load(candidate);
      if (other != null && await _ref.read(samePictureProvider)(image, other)) {
        return candidate;
      }
    }
    return null;
  }

  bool _isBigger(Post post, Post than) {
    if (post.isVideo || post.isAnimated || !_hasOriginal(post)) return false;
    if (post.width <= 0 || post.height <= 0) return false;

    final shape = (post.width / post.height) / (than.width / than.height);
    return (shape - 1).abs() <= _kMaxShapeDifference &&
        post.width * post.height >= than.width * than.height * _kMinGrowth;
  }

  Future<Uint8List?> _load(PostCopy copy) async {
    final provider = imageQueryProvider(
      PostImageSource(copy.post, copy.site.auth),
    );
    // Kept until it's done.
    final subscription = _ref.listen(provider, (_, _) {});
    try {
      return (await _ref.read(provider.future)).images.firstOrNull;
    } finally {
      subscription.close();
    }
  }

  /// One profile for each site that can be searched by image.
  List<BooruConfig> get _engines => {
    for (final site in _ref.read(booruConfigProvider))
      if (_ref
              .read(booruEngineRegistryProvider)
              .getRepository(site.auth.booruType)
              ?.canSearchByImage(site.auth) ??
          false)
        Uri.tryParse(site.url)?.host ?? site.url: site,
  }.values.toList();
}
