// Dart imports:
import 'dart:async';

// Package imports:
import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../../foundation/loggers.dart';
import '../../account_sync/providers.dart';
import '../../account_sync/types.dart';
import '../../bookmarks/providers.dart';
import '../../configs/config/types.dart';
import '../../configs/manage/providers.dart';
import '../../multi_search/providers.dart';
import '../../multi_search/types.dart';
import '../../posts/favorites/providers.dart';
import '../../posts/post/types.dart';
import 'save_everywhere_feedback.dart';
import 'save_everywhere_settings.dart';

const _kMaxTries = 3;
const _kMaxFound = 500;
const _kRateLimitDelay = Duration(seconds: 30);
const _kRetryDelay = Duration(seconds: 3);

enum SiteSaveStatus {
  saved,

  /// Everything was saved there before.
  unchanged,

  /// The site doesn't have the image.
  missing,
  failed,
}

typedef SiteSave = ({
  BooruConfig site,
  SiteSaveStatus status,

  /// Likes are on, but the profile can't like.
  bool cannotLike,
});

typedef SaveEverywhereOutcome = ({
  List<SiteSave> sites,

  /// No image had an MD5 to look for.
  bool withoutMd5,
});

final saveEverywhereProvider = Provider<SaveEverywhere>(SaveEverywhere.new);

/// Likes and bookmarks a post on the user's other sites, matched by MD5.
class SaveEverywhere {
  SaveEverywhere(this._ref);

  final Ref _ref;
  final _queues = <int, _SiteQueue>{};

  /// Copies found before, as liking and bookmarking often follow each other.
  final _found = <(int, String), Post>{};

  SaveEverywhereSettings get _settings =>
      _ref.read(saveEverywhereSettingsProvider) ??
      const SaveEverywhereSettings();

  /// Sites other than the one with [auth] that posts are saved on.
  List<BooruConfig> otherSites(BooruConfigAuth auth) => _sitesExcept([auth]);

  List<BooruConfig> _sitesExcept(Iterable<BooruConfigAuth> auths) {
    final settings = _settings;
    final hosts = {for (final auth in auths) _hostOf(auth)};
    final seen = <(String, String?)>{};

    return [
      for (final site in _ref.read(booruConfigProvider))
        if (settings.includes(site) &&
            !hosts.contains(_hostOf(site.auth)) &&
            // Two profiles can share an account.
            seen.add((_hostOf(site.auth), site.auth.login)))
          site,
    ];
  }

  /// Called after the user liked, bookmarked or downloaded [posts].
  ///
  /// [likes] and [bookmarks] narrow down the user's choice for other sites.
  void onSaved(
    BooruConfigAuth auth,
    List<Post> posts, {
    bool likes = true,
    bool bookmarks = true,
  }) {
    if (!_settings.automatic || posts.isEmpty) return;
    unawaited(
      _saveAutomatically(auth, posts, (likes: likes, bookmarks: bookmarks)),
    );
  }

  /// Called after the user saved images on several sites at once. [posts] holds
  /// a copy of each image, and [savedOn] the sites that were taken care of.
  void onSavedOnSites(
    List<BooruConfig> savedOn,
    List<({BooruConfigAuth auth, Post post})> posts, {
    bool likes = true,
    bool bookmarks = true,
  }) {
    if (!_settings.automatic || posts.isEmpty) return;
    unawaited(
      _saveOnRemaining(savedOn, posts, (likes: likes, bookmarks: bookmarks)),
    );
  }

  Future<void> _saveOnRemaining(
    List<BooruConfig> savedOn,
    List<({BooruConfigAuth auth, Post post})> posts,
    _Kinds kinds,
  ) async {
    final others = _sitesExcept(savedOn.map((e) => e.auth));
    if (_savesNothing(kinds) || others.isEmpty) return;

    final md5s = <String>{
      for (final (:auth, :post) in posts) ?await md5Of(auth, post),
    }.toList();
    _showAutomatic((
      sites: md5s.isEmpty
          ? const <SiteSave>[]
          : await Future.wait([
              for (final site in others) _saveOn(site, md5s, kinds),
            ]),
      withoutMd5: md5s.isEmpty,
    ));
  }

  bool _savesNothing(_Kinds kinds) =>
      !(_settings.likes && kinds.likes) &&
      !(_settings.bookmarks && kinds.bookmarks);

  void _showAutomatic(SaveEverywhereOutcome outcome) {
    final unchanged = outcome.sites.every(
      (e) => e.status == SiteSaveStatus.unchanged,
    );
    if (unchanged && !outcome.withoutMd5) return;

    _ref.read(saveEverywhereFeedbackProvider).showOutcome(outcome);
  }

  Future<void> _saveAutomatically(
    BooruConfigAuth auth,
    List<Post> posts,
    _Kinds kinds,
  ) async {
    if (_savesNothing(kinds) || otherSites(auth).isEmpty) return;

    _showAutomatic(
      await _save(auth, posts, includeSource: false, kinds: kinds),
    );
  }

  /// Saves [posts] of the site with [auth] on the other sites, and also on
  /// that site if [includeSource] is true.
  Future<SaveEverywhereOutcome> save(
    BooruConfigAuth auth,
    List<Post> posts, {
    required bool includeSource,
  }) => _save(auth, posts, includeSource: includeSource, kinds: _allKinds);

  Future<SaveEverywhereOutcome> _save(
    BooruConfigAuth auth,
    List<Post> posts, {
    required bool includeSource,
    required _Kinds kinds,
  }) async {
    final source = _configOf(auth);
    final saving = <Future<SiteSave>>[
      if (includeSource && source != null) _saveOnSource(source, posts),
    ];

    final others = otherSites(auth);
    final md5s = others.isEmpty
        ? const <String>[]
        : await _md5sOf(source, posts);
    if (md5s.isNotEmpty) {
      saving.addAll([for (final site in others) _saveOn(site, md5s, kinds)]);
    }

    return (
      sites: await Future.wait(saving),
      withoutMd5: others.isNotEmpty && md5s.isEmpty,
    );
  }

  /// The MD5 of [post], asking its site if the listing didn't have it.
  Future<String?> md5Of(BooruConfigAuth auth, Post post) async =>
      (await _md5sOf(_configOf(auth), [post])).firstOrNull;

  /// The post with the same image on [site]. Null if it has none.
  Future<Post?> findOn(BooruConfig site, String md5) async =>
      _found[(site.id, md5)] ??
      await _queueOf(site).run((request) async {
        final post = (await request((e) => e.findByMd5([md5])))[md5];
        if (post != null) _found[(site.id, md5)] = post;
        return post;
      });

  /// Whether the user liked [post] on [site], or null if that isn't known.
  Future<bool?> isLiked(BooruConfig site, Post post) async {
    if (_ref.read(copyFavoriteStatusProvider((site.auth, post))) ?? false) {
      return true;
    }
    final liked = await _queueOf(site).run(
      (request) => request((e) => e.isLiked(post)),
    );
    if (liked != null) return liked;

    // Once all likes were read, the ones that are missing aren't there.
    final account = likesAccountOf(site.auth);
    final knowsAll =
        account != null && _ref.read(likedPostsProvider(account)).complete;
    return knowsAll ? false : null;
  }

  Future<List<String>> _md5sOf(BooruConfig? source, List<Post> posts) async {
    final md5s = <String>{};

    for (final post in posts) {
      if (md5KeyOf(post) case final md5?) {
        md5s.add(md5);
      } else if (source != null) {
        try {
          final md5 = await _queueOf(source).run(
            (request) => request((site) => site.md5Of(post.id)),
          );
          if (md5 != null) md5s.add(md5);
        } catch (e) {
          _logError('MD5 lookup failed on ${source.name}', e);
        }
      }
    }

    return md5s.toList();
  }

  Future<SiteSave> _saveOnSource(BooruConfig site, List<Post> posts) =>
      _queueOf(site).run((request) async {
        final canLike = await _canLike(site);
        final result = _Result();
        for (final post in posts) {
          await _savePost(
            site,
            post,
            request,
            result,
            like: canLike ?? false,
            bookmark: _settings.bookmarks,
          );
        }

        return result.toSave(site, cannotLike: canLike == false);
      });

  Future<SiteSave> _saveOn(
    BooruConfig site,
    List<String> md5s,
    _Kinds kinds,
  ) => _queueOf(site).run((request) async {
    final canLike = kinds.likes ? await _canLike(site) : null;
    final result = _Result();
    final batchSize = _ref.read(syncSiteProvider(site)).lookupBatchSize;

    for (final batch in md5s.slices(batchSize)) {
      final unknown = [
        for (final md5 in batch)
          if (!_found.containsKey((site.id, md5))) md5,
      ];
      if (unknown.isNotEmpty) {
        try {
          if (_found.length > _kMaxFound) _found.clear();
          final found = await request((e) => e.findByMd5(unknown));
          for (final MapEntry(key: md5, value: post) in found.entries) {
            _found[(site.id, md5)] = post;
          }
        } catch (e) {
          _logError('MD5 lookup failed on ${site.name}', e);
          result.failed = true;
          continue;
        }
      }

      for (final md5 in batch) {
        if (_found[(site.id, md5)] case final post?) {
          await _savePost(
            site,
            post,
            request,
            result,
            like: canLike ?? false,
            bookmark: _settings.bookmarks && kinds.bookmarks,
          );
        }
      }
    }

    return result.toSave(site, cannotLike: canLike == false);
  });

  Future<void> _savePost(
    BooruConfig site,
    Post post,
    _Request request,
    _Result result, {
    required bool like,
    required bool bookmark,
  }) async {
    result
      ..found = true
      ..attempted = like || bookmark;

    if (bookmark) {
      try {
        final bookmarks = await _ref.read(bookmarkProvider.future);
        if (!bookmarks.isBookmarked(post, site.auth.booruIdHint)) {
          await _ref.read(syncSiteProvider(site)).bookmark(post);
          result.changed = true;
        }
      } catch (e) {
        _logError('Bookmark failed for ${site.name}', e);
        result.failed = true;
      }
    }

    if (like &&
        _ref.read(copyFavoriteStatusProvider((site.auth, post))) != true) {
      try {
        await request((e) => e.like(post));
        result.changed = true;
      } catch (e) {
        _logError('Like failed on ${site.name}', e);
        result.failed = true;
      }
    }
  }

  /// Null when likes are turned off.
  Future<bool?> _canLike(BooruConfig site) async {
    if (!_settings.likes) return null;

    try {
      return await _ref.read(syncCanLikeProvider(site.auth).future);
    } catch (_) {
      return false;
    }
  }

  BooruConfig? _configOf(BooruConfigAuth auth) {
    final sites = _ref.read(booruConfigProvider);

    return sites.firstWhereOrNull((e) => e.auth == auth) ??
        sites.firstWhereOrNull((e) => _hostOf(e.auth) == _hostOf(auth));
  }

  String _hostOf(BooruConfigAuth auth) =>
      Uri.tryParse(auth.url)?.host ?? auth.url;

  _SiteQueue _queueOf(BooruConfig site) => _queues[site.id] ??= _SiteQueue(
    // Read each time, since the profile can be edited.
    () => _ref.read(
      syncSiteProvider(
        _ref
                .read(booruConfigProvider)
                .firstWhereOrNull((e) => e.id == site.id) ??
            site,
      ),
    ),
  );

  void _logError(String message, Object error) => _ref
      .read(loggerProvider)
      .error('SaveEverywhere', '$message: ${error.runtimeType}');
}

class _Result {
  var found = false;
  var attempted = false;
  var changed = false;
  var failed = false;

  SiteSave toSave(BooruConfig site, {required bool cannotLike}) => (
    site: site,
    status: switch (this) {
      _Result(failed: true) => SiteSaveStatus.failed,
      _Result(found: false) => SiteSaveStatus.missing,
      _Result(attempted: false) => SiteSaveStatus.failed,
      _Result(changed: true) => SiteSaveStatus.saved,
      _ => SiteSaveStatus.unchanged,
    },
    cannotLike: cannotLike && found,
  );
}

typedef _Kinds = ({bool likes, bool bookmarks});

const _Kinds _allKinds = (likes: true, bookmarks: true);

typedef _Request = Future<T> Function<T>(Future<T> Function(SyncSite) send);

/// Runs one job at a time on a site, with its requests spaced out.
class _SiteQueue {
  _SiteQueue(this._site);

  final SyncSite Function() _site;
  Future<void> _last = Future.value();
  Future<void> _ready = Future.value();

  Future<T> run<T>(Future<T> Function(_Request request) job) {
    final result = _last.then((_) => job(_request));
    _last = result.then((_) {}, onError: (_) {});

    return result;
  }

  Future<T> _request<T>(Future<T> Function(SyncSite) send) async {
    for (var tries = 1; ; tries++) {
      await _ready;
      final site = _site();
      try {
        return await send(site);
      } on SyncFailure catch (e) {
        final delay = switch (e.reason) {
          SyncFailureReason.rateLimited =>
            e.retryAfter ?? _kRateLimitDelay * tries,
          SyncFailureReason.unavailable => _kRetryDelay,
          SyncFailureReason.unauthorized || SyncFailureReason.rejected => null,
        };
        if (delay == null || tries >= _kMaxTries) rethrow;
        await Future<void>.delayed(delay);
      } finally {
        _ready = Future.delayed(site.pace);
      }
    }
  }
}
