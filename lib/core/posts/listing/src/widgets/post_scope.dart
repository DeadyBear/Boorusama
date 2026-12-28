// Dart imports:
import 'dart:async';

// Flutter imports:
import 'package:flutter/foundation.dart';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../../../foundation/loggers.dart';
import '../../../../blacklists/providers.dart';
import '../../../../bookmarks/providers.dart';
import '../../../../configs/config/providers.dart';
import '../../../../settings/providers.dart';
import '../../../../my_lists/providers.dart';
import '../../../hidden/providers.dart';
import '../../../post/types.dart';
import '../types/page_mode.dart';
import 'post_duplicate_checker.dart';
import 'post_grid_controller.dart';

/// Enough posts to fill a tall screen with a small grid.
const _kMinShownPosts = 20;
const _kMaxExtraPages = 5;

class PostScope<T extends Post> extends ConsumerStatefulWidget {
  const PostScope({
    required this.fetcher,
    required this.builder,
    super.key,
    this.duplicateCheckMode = DuplicateCheckMode.id,
    this.pageMode,
    this.initialPage,
    this.hiddenPostIdsFetcher,
    this.blacklistedTagsFetcher,
    this.bookmarkedUrlsResolver,
    this.tagsOf,
  });

  final PostGridFetcher<T> fetcher;
  final Widget Function(
    BuildContext context,
    PostGridController<T> controller,
  )
  builder;

  /// Replace the current profile's hidden posts and blacklist.
  final Iterable<int> Function()? hiddenPostIdsFetcher;
  final Future<Set<String>> Function()? blacklistedTagsFetcher;

  /// Turns the URLs of all bookmarks into those of the posts to hide with
  /// them, for posts with more than one image URL.
  final Set<String> Function(Set<String> urls)? bookmarkedUrlsResolver;

  /// All tags of a post, for posts with more than one copy.
  final Set<String> Function(T post)? tagsOf;
  final PageMode? pageMode;
  final int? initialPage;
  final DuplicateCheckMode duplicateCheckMode;

  static PostGridController<T>? maybeOf<T extends Post>(BuildContext context) {
    final inherited = context
        .dependOnInheritedWidgetOfExactType<_PostScope<T>>();

    return inherited?.controller;
  }

  static PostGridController<T> of<T extends Post>(BuildContext context) {
    final inherited = context
        .dependOnInheritedWidgetOfExactType<_PostScope<T>>();

    if (inherited == null) {
      throw Exception('No PostScope found in the widget tree');
    }

    return inherited.controller;
  }

  @override
  ConsumerState<PostScope<T>> createState() => _PostScopeState();
}

class _PostScopeState<T extends Post> extends ConsumerState<PostScope<T>> {
  late final PostGridController<T> _controller;
  var _extraPages = 0;

  bool get _hidesBookmarks =>
      ref.read(settingsProvider).bookmarkFilterType.shouldFilterBookmarks;

  /// Loads a few more pages when hiding bookmarks or posts outside the user's
  /// lists leaves too few to scroll, as nothing else would load them.
  void _fillShortList() {
    if (!mounted || !(_hidesBookmarks || _controller.showsWantedOnly)) return;
    if (_controller.refreshing) {
      _extraPages = 0;
      return;
    }

    final loaded = _controller.allItems.length;
    final shown = _controller.items.length;
    if (_controller.loadState != PostFeedLoadState.idle ||
        shown >= _kMinShownPosts ||
        shown == loaded ||
        _extraPages >= _kMaxExtraPages) {
      return;
    }

    _extraPages++;
    _controller.loadMore();
  }

  @override
  void initState() {
    super.initState();

    _controller = PostGridController<T>(
      fetcher: widget.fetcher,
      duplicateTracker: PostDuplicateTracker<T>(
        mode: widget.duplicateCheckMode,
      ),
      blacklistedTagsFetcher: () {
        if (!mounted) return Future.value({});
        if (widget.blacklistedTagsFetcher case final fetch?) return fetch();

        return ref.read(blacklistTagsProvider(ref.readConfigFilter).future);
      },
      pageMode:
          widget.pageMode ??
          ref.read(
            imageListingSettingsProvider.select((value) => value.pageMode),
          ),
      blacklistedUrlsFetcher: () async {
        try {
          final settings = ref.read(settingsProvider);

          if (!settings.bookmarkFilterType.shouldFilterBookmarks) {
            return const {};
          }

          final bookmarkState = await ref.read(bookmarkProvider.future);

          final urls = bookmarkState.bookmarks.map((e) => e.url).toSet();

          return widget.bookmarkedUrlsResolver?.call(urls) ?? urls;
        } catch (_) {
          return const {};
        }
      },
      hiddenPostIdsFetcher: () {
        if (!mounted) return const [];
        if (widget.hiddenPostIdsFetcher case final fetch?) return fetch();

        return ref.read(
          hiddenPostsProvider(ref.readConfigAuth.hiddenPostsSite),
        );
      },
      disabledTagsFetcher: () =>
          mounted ? ref.read(disabledBlacklistTagsProvider) : const {},
      onTagsToggled: (tags, {required enabled}) {
        if (!mounted) return;
        final notifier = ref.read(disabledBlacklistTagsProvider.notifier);
        unawaited(enabled ? notifier.enable(tags) : notifier.disable(tags));
      },
      wantedTagsFetcher: () =>
          mounted ? ref.read(wantedListTagsProvider) : null,
      tagsOf: widget.tagsOf,
      mountedChecker: () => mounted,
      forcedPageMode: widget.pageMode != null,
      initialPage: widget.initialPage,
      onError: (message) {
        ref.read(loggerProvider).error('Posts', message);
      },
    )..addListener(_fillShortList);
  }

  @override
  void dispose() {
    _controller.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref
      ..listen(
        imageListingSettingsProvider.select((value) => value.pageMode),
        (previous, next) {
          if (widget.pageMode != null) return; // Skip if pageMode is forced
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            _controller.setPageMode(next);
          });
        },
      )
      ..listen(
        settingsProvider.select((value) => value.bookmarkFilterType),
        (previous, next) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            _extraPages = 0;
            _controller.refreshHiddenPosts();
          });
        },
      )
      ..listen(
        wantedListTagsProvider,
        (previous, next) {
          if (setEquals(previous, next)) return;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            _extraPages = 0;
            _controller.refreshHiddenPosts();
          });
        },
      )
      ..listen(
        disabledBlacklistTagsProvider,
        (previous, next) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            _controller.refreshDisabledTags();
          });
        },
      )
      ..listen(
        hiddenPostsProvider(ref.watchConfigAuth.hiddenPostsSite),
        (previous, next) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            _controller.refreshHiddenPosts();
          });
        },
      )
      ..listen(
        blacklistTagsProvider(ref.watchConfigFilter),
        (previous, next) {
          if (widget.blacklistedTagsFetcher != null) return;
          if (previous != next) {
            next.when(
              data: (tags) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!mounted) return;
                  _controller.setBlacklistedTags(tags);
                });
              },
              error: (error, st) {},
              loading: () {},
            );
          }
        },
      );

    return _PostScope<T>(
      controller: _controller,
      child: widget.builder(context, _controller),
    );
  }
}

class RawPostScope<T extends Post> extends ConsumerStatefulWidget {
  const RawPostScope({
    required this.fetcher,
    required this.builder,
    required this.onError,
    super.key,
    this.duplicateCheckMode = DuplicateCheckMode.id,
  });

  final PostGridFetcher<T> fetcher;
  final Widget Function(
    BuildContext context,
    PostGridController<T> controller,
  )
  builder;

  final DuplicateCheckMode duplicateCheckMode;
  final void Function(String message) onError;

  @override
  ConsumerState<RawPostScope<T>> createState() => _RawPostScopeState();
}

class _RawPostScopeState<T extends Post>
    extends ConsumerState<RawPostScope<T>> {
  late final _controller = PostGridController<T>(
    fetcher: widget.fetcher,
    duplicateTracker: PostDuplicateTracker<T>(
      mode: widget.duplicateCheckMode,
    ),
    blacklistedTagsFetcher: () async => {},
    pageMode: ref.read(
      imageListingSettingsProvider.select((value) => value.pageMode),
    ),
    mountedChecker: () => mounted,
    onError: widget.onError,
  );

  @override
  void dispose() {
    _controller.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _PostScope<T>(
      controller: _controller,
      child: widget.builder(context, _controller),
    );
  }
}

class _PostScope<T extends Post> extends InheritedWidget {
  const _PostScope({
    required this.controller,
    required super.child,
    super.key,
  });
  final PostGridController<T> controller;

  @override
  bool updateShouldNotify(_PostScope oldWidget) {
    return controller != oldWidget.controller;
  }
}
