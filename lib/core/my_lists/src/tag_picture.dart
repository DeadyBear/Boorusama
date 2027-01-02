// Dart imports:
import 'dart:async';
import 'dart:collection';
import 'dart:convert';

// Flutter imports:
import 'package:flutter/services.dart';

// Package imports:
import 'package:collection/collection.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../cache/providers.dart';
import '../../configs/config/types.dart';
import '../../configs/manage/providers.dart';
import '../../images/booru_image.dart';
import '../../images/manual_loading.dart';
import '../../images/providers.dart';
import '../../developer_options/providers.dart';
import '../../multi_search/routes.dart';
import '../../multi_search/types.dart';
import '../../posts/hidden/providers.dart';
import '../../posts/post/types.dart';
import 'my_lists.dart';
import 'picture_finder.dart';
import 'picture_settings.dart';

const _kStoreKey = 'character_pictures';
const _kMaxSaved = 1000;
const _kMaxRequests = 2;

/// Those that are only scrolled past aren't asked for.
const _kDelay = Duration(milliseconds: 300);

/// Pictures by tag. Saved, so each is only asked for once. Null if there is
/// none, which isn't saved as there may be one later.
final tagPicturesProvider =
    NotifierProvider<TagPicturesNotifier, Map<String, SitePicture?>>(
      TagPicturesNotifier.new,
    );

class TagPicturesNotifier extends Notifier<Map<String, SitePicture?>> {
  final _waiting = Queue<String>();
  final _asked = <String>{};
  var _running = 0;

  /// Changes when pictures of earlier settings are no longer wanted.
  var _run = Object();
  var _disposed = false;

  @override
  Map<String, SitePicture?> build() {
    final settings = ref.watch(pictureSettingsProvider).encode();
    _startOver();
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    final sites = {
      for (final site in ref.watch(booruConfigProvider))
        site.auth.hiddenPostsSite,
    };
    for (final site in sites) {
      ref.listen(hiddenPostsProvider(site), (_, _) => _replaceHidden());
    }

    final saved = ref.watch(miscDataStoreProvider).get(_kStoreKey);
    try {
      return switch (saved == null ? null : jsonDecode(saved)) {
        {'settings': final String of, 'pictures': final Map pictures}
            when of == settings =>
          {
            for (final MapEntry(:key, :value) in pictures.entries)
              if ((key, value) case (
                final String tag,
                [final int siteId, final String url, final String postId],
              ))
                if ((siteId: siteId, url: url, postId: postId)
                    case final picture when !isPictureHidden(ref, picture))
                  tag: picture,
          },
        _ => const {},
      };
    } on FormatException {
      return const {};
    }
  }

  void _startOver() {
    _run = Object();
    // Those not asked for yet still have to be.
    _asked.retainAll(_waiting);
  }

  /// Looks for other pictures in place of those the user has hidden now.
  void _replaceHidden() {
    final hidden = {
      for (final MapEntry(:key, :value) in state.entries)
        if (value != null && isPictureHidden(ref, value)) key,
    };
    if (hidden.isEmpty) return;

    _asked.removeAll(hidden);
    state = {
      for (final MapEntry(:key, :value) in state.entries)
        if (!hidden.contains(key)) key: value,
    };
  }

  /// Looks for new pictures of everything.
  void clear() {
    _startOver();
    state = const {};
  }

  void load(String tag) {
    if (state.containsKey(tag) || !_asked.add(tag)) return;

    // Those on screen now come before those that were.
    _waiting.addFirst(tag);
    unawaited(_next());
  }

  Future<void> _next() async {
    if (_running >= _kMaxRequests || _waiting.isEmpty) return;

    final run = _run;
    final tag = _waiting.removeFirst();
    _running++;
    try {
      final picture = await ref.read(pictureFinderProvider)(tag);
      if (identical(run, _run)) await _save(tag, picture);
    } catch (_) {
      // May work when it's shown again.
      if (identical(run, _run)) _asked.remove(tag);
    } finally {
      _running--;
    }
    if (_disposed) return;

    if (!identical(run, _run)) load(tag);
    unawaited(_next());
  }

  Future<void> _save(String tag, SitePicture? picture) {
    state = {...state, tag: picture};
    final found = [
      for (final MapEntry(:key, :value) in state.entries)
        if (value != null)
          MapEntry(key, [value.siteId, value.url, value.postId]),
    ];

    return ref
        .read(miscDataStoreProvider)
        .put(
          _kStoreKey,
          jsonEncode({
            'settings': ref.read(pictureSettingsProvider).encode(),
            'pictures': Map.fromEntries(
              found.skip((found.length - _kMaxSaved).clamp(0, found.length)),
            ),
          }),
        );
  }
}

/// Covers of the titles in the user's lists, by main tag.
final _titleCoversProvider = Provider<Map<String, String>>((ref) {
  final covers = <String, String>{};
  for (final list in ref.watch(myListsProvider.select((e) => e.lists))) {
    for (final title in list.titles) {
      if ((title.tags?.firstOrNull, title.cover) case (
        final tag?,
        final cover?,
      )) {
        covers.putIfAbsent(tag, () => cover);
      }
    }
  }
  return covers;
});

/// Covers aren't on a booru, so nothing of the user's profiles is sent along.
final _coverDioProvider = Provider<Dio>((_) => Dio());

/// A picture of what a tag stands for, which is looked for when it's first
/// shown. Fills the space it has without a [size].
/// The tag whose post is being loaded.
final _openingProvider = StateProvider.autoDispose<String?>((_) => null);

/// Opens the post a picture is from, or shows the cover of a title. Does nothing
/// if there is no picture.
Future<void> openTagPicture(
  BuildContext context,
  WidgetRef ref,
  String? tag, {
  required bool isTitle,
  String? cover,
}) async {
  final shownCover = isTitle
      ? cover ?? ref.read(_titleCoversProvider)[tag]
      : null;
  if (shownCover != null) {
    unawaited(HapticFeedback.mediumImpact());
    return showDialog<void>(
      context: context,
      builder: (_) => _CoverDialog(url: shownCover),
    );
  }

  final picture = ref.read(tagPicturesProvider)[tag];
  final opening = ref.read(_openingProvider.notifier);
  if (picture == null || opening.state != null) return;

  unawaited(HapticFeedback.mediumImpact());
  opening.state = tag;
  final failed = context.t.my_lists.pictures.open_failed;
  PostCopy? source;
  try {
    source = await ref.read(pictureSourceProvider)(picture);
  } catch (_) {
    // Told below.
  } finally {
    if (opening.mounted) opening.state = null;
  }
  // The user may have gone elsewhere meanwhile.
  if (!context.mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return;

  if (source == null) {
    Kurumi.showErrorToast(context, failed);
    return;
  }
  goToMultiSearchDetailsPage(
    ref,
    feed: FixedPostFeed([
      MultiSearchPost(id: 0, primary: source, sites: [source.site]),
    ]),
    index: 0,
    thumbnailUrl: picture.url,
  );
}

class _CoverDialog extends ConsumerWidget {
  const _CoverDialog({required this.url});

  final String url;

  @override
  Widget build(BuildContext context, WidgetRef ref) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: () => Navigator.of(context).pop(),
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: InteractiveViewer(
        child: BooruRawImage(
          dio: ref.watch(_coverDioProvider),
          imageUrl: url,
          imageCacheManager: ref.watch(defaultImageCacheManagerProvider),
          aspectRatio: null,
          fit: BoxFit.contain,
        ),
      ),
    ),
  );
}

class TagPicture extends ConsumerStatefulWidget {
  const TagPicture.character({required String this.tag, this.size, super.key})
    : isTitle = false,
      cover = null;

  /// Prefers the [cover] of a title, or one the lists have for the tag.
  const TagPicture.title({
    required this.tag,
    this.cover,
    this.size,
    super.key,
  }) : isTitle = true;

  /// Null for titles without one.
  final String? tag;
  final String? cover;
  final double? size;
  final bool isTitle;

  @override
  ConsumerState<TagPicture> createState() => _TagPictureState();
}

class _TagPictureState extends ConsumerState<TagPicture> {
  Timer? _timer;

  String? _coverFrom(Map<String, String> covers) =>
      widget.isTitle ? widget.cover ?? covers[widget.tag] : null;

  @override
  void initState() {
    super.initState();
    _lookUp();
  }

  @override
  void didUpdateWidget(TagPicture oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tag != widget.tag) _lookUp();
  }

  void _lookUp() {
    _timer?.cancel();
    final tag = widget.tag;
    if (tag == null ||
        _coverFrom(ref.read(_titleCoversProvider)) != null ||
        ref.read(tagPicturesProvider).containsKey(tag) ||
        !ref.read(automaticMediaLoadingEnabledProvider)) {
      return;
    }
    _timer = Timer(
      _kDelay,
      () => ref.read(tagPicturesProvider.notifier).load(tag),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    final radius = BorderRadius.circular(size == null ? 8 : size / 4);
    final cover = ref.watch(_titleCoversProvider.select(_coverFrom));
    // Other settings or a new try start with nothing.
    ref.listen(
      tagPicturesProvider.select((e) => e.containsKey(widget.tag)),
      (_, isKnown) {
        if (!isKnown) _lookUp();
      },
    );
    final picture = ref.watch(
      tagPicturesProvider.select((e) => e[widget.tag]),
    );
    final auth = ref.watch(
      booruConfigProvider.select(
        (e) => e.firstWhereOrNull((e) => e.id == picture?.siteId)?.auth,
      ),
    );
    final mayLoad =
        ref.watch(automaticMediaLoadingEnabledProvider) &&
        !ref.watch(manualImageLoadingProvider);

    final Widget child;
    if (cover != null && mayLoad) {
      child = BooruRawImage(
        dio: ref.watch(_coverDioProvider),
        imageUrl: cover,
        imageCacheManager: ref.watch(defaultImageCacheManagerProvider),
        aspectRatio: null,
        borderRadius: radius,
        fit: BoxFit.cover,
        forceFill: true,
      );
    } else if (cover == null && picture != null && auth != null) {
      child = BooruImage(
        config: auth,
        imageUrl: picture.url,
        aspectRatio: null,
        borderRadius: radius,
        fit: BoxFit.cover,
        forceFill: true,
      );
    } else {
      child = DecoratedBox(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: radius,
        ),
        child: Center(
          child: KurumiIcon(
            widget.isTitle ? KurumiIcons.image : KurumiIcons.person,
            size: size == null ? 32 : size * 0.6,
          ),
        ),
      );
    }

    final canOpen = cover != null || (picture != null && auth != null);
    final isOpening =
        widget.tag != null && ref.watch(_openingProvider) == widget.tag;
    final content = GestureDetector(
      onLongPress: canOpen
          ? () => unawaited(
              openTagPicture(
                context,
                ref,
                widget.tag,
                isTitle: widget.isTitle,
                cover: widget.cover,
              ),
            )
          : null,
      child: Stack(
        fit: StackFit.expand,
        children: [
          child,
          if (isOpening)
            const Center(
              child: SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
        ],
      ),
    );

    return size == null
        ? SizedBox.expand(child: content)
        : SizedBox.square(dimension: size, child: content);
  }
}
