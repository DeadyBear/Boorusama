// Dart imports:
import 'dart:async';
import 'dart:collection';
import 'dart:convert';

// Package imports:
import 'package:collection/collection.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
import '../../posts/hidden/providers.dart';
import 'locked_pictures.dart';
import 'my_lists.dart';
import 'picture_finder.dart';
import 'picture_menu.dart';
import 'picture_settings.dart';
import 'rejected_pictures.dart';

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

  /// What is running, by tag, to tell a newer lookup apart.
  final _lookups = <String, Object>{};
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
      ref.listen(hiddenPostsProvider(site), (_, _) => _replaceUnwanted());
    }

    ref.listen(rejectedPicturesProvider, (_, _) => _replaceUnwanted());
    var artists = ref.read(hiddenArtistNamesProvider);
    ref.listen(hiddenArtistsProvider, (_, hidden) {
      final isNew = hidden.any((e) => !artists.contains(e));
      artists = artists.addAll(hidden);
      _replaceUnwanted(hasNewArtist: isNew);
    });

    ref.listen(
      lockedPicturesProvider,
      (_, _) => state = {...state, ..._locked()},
    );

    return {..._saved(settings), ..._locked()};
  }

  Map<String, SitePicture> _saved(String settings) {
    final saved = ref.watch(miscDataStoreProvider).get(_kStoreKey);
    try {
      return switch (saved == null ? null : jsonDecode(saved)) {
        {'settings': final String of, 'pictures': final Map pictures}
            when of == settings =>
          {
            for (final MapEntry(:key, :value) in pictures.entries)
              if ((key, decodePicture(value))
                  case (
                    final String tag,
                    final picture?,
                  )
                  when !isPictureUnwanted(ref, tag, picture))
                tag: picture,
          },
        _ => const {},
      };
    } on FormatException {
      return const {};
    }
  }

  /// Without those of sites the user no longer has.
  Map<String, SitePicture> _locked() {
    final sites = {for (final site in ref.read(booruConfigProvider)) site.id};
    return {
      for (final MapEntry(:key, :value)
          in ref.read(lockedPicturesProvider).entries)
        if (sites.contains(value.siteId) && !isPictureUnwanted(ref, key, value))
          key: value,
    };
  }

  void _startOver() {
    _run = Object();
    // Those not asked for yet still have to be.
    _asked.retainAll(_waiting);
  }

  /// Looks for other pictures in place of those the user has hidden or
  /// turned down now.
  ///
  /// Not every site tells the artists of a post. Those may be by an artist that
  /// was hidden just now, so they are looked up again.
  void _replaceUnwanted({bool hasNewArtist = false}) {
    final locked = ref.read(lockedPicturesProvider);
    final hidden = {
      for (final MapEntry(:key, :value) in state.entries)
        if (value != null &&
            (isPictureUnwanted(ref, key, value) ||
                (hasNewArtist &&
                    value.artists == null &&
                    !locked.containsKey(key))))
          key,
    };
    if (hidden.isEmpty) return;

    unawaited(ref.read(lockedPicturesProvider.notifier).unlock(hidden));

    _asked.removeAll(hidden);
    state = {
      for (final MapEntry(:key, :value) in state.entries)
        if (!hidden.contains(key)) key: value,
    };
  }

  /// Looks for new pictures of everything that isn't locked.
  void clear() {
    _startOver();
    state = _locked();
  }

  /// Doesn't use [picture] for [tag] from now on.
  Future<void> reject(String tag, SitePicture picture) => ref
      .read(rejectedPicturesProvider.notifier)
      .reject(tag, pictureIdOf(ref, picture));

  /// Goes back to a picture that was turned down.
  Future<void> allow(String tag, SitePicture picture) async {
    await ref
        .read(rejectedPicturesProvider.notifier)
        .allow(tag, pictureIdOf(ref, picture));
    await _save(tag, picture);
  }

  /// Uses a picture the user picked, and keeps it.
  Future<void> choose(String tag, SitePicture picture) async {
    final locks = ref.read(lockedPicturesProvider.notifier);
    await allow(tag, picture);
    await locks.lock(tag, picture);
  }

  /// Looks for another picture of [tag], as it's searched for differently now.
  Future<void> lookAgain(String tag) async {
    _lookups.remove(tag);
    _waiting.remove(tag);
    _asked.remove(tag);
    unawaited(ref.read(lockedPicturesProvider.notifier).unlock([tag]));
    state = {...state}..remove(tag);
    await _persist();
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
    final lookup = _lookups[tag] = Object();
    bool isWanted() => identical(run, _run) && _lookups[tag] == lookup;
    _running++;
    try {
      final picture = await ref.read(pictureFinderProvider)(tag);
      // The user may have brought one back meanwhile.
      if (isWanted() && !state.containsKey(tag)) {
        await _save(tag, picture);
      }
    } catch (_) {
      // May work when it's shown again.
      if (isWanted()) _asked.remove(tag);
    } finally {
      _running--;
    }
    if (_disposed) return;

    if (!identical(run, _run)) load(tag);
    unawaited(_next());
  }

  Future<void> _save(String tag, SitePicture? picture) {
    state = {...state, tag: picture};
    return _persist();
  }

  Future<void> _persist() {
    final found = [
      for (final MapEntry(:key, :value) in state.entries)
        if (value != null) MapEntry(key, encodePicture(value)),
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
final titleCoversProvider = Provider<Map<String, String>>((ref) {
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
final coverDioProvider = Provider<Dio>((_) => Dio());

/// A picture of what a tag stands for, which is looked for when it's first
/// shown. Fills the space it has without a [size].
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
        _coverFrom(ref.read(titleCoversProvider)) != null ||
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
    final isLocked = ref.watch(
      lockedPicturesProvider.select((e) => e.containsKey(widget.tag)),
    );
    // What the user picked comes before the cover.
    final cover = isLocked && auth != null
        ? null
        : ref.watch(titleCoversProvider.select(_coverFrom));
    final mayLoad =
        ref.watch(automaticMediaLoadingEnabledProvider) &&
        !ref.watch(manualImageLoadingProvider);

    final Widget child;
    if (cover != null && mayLoad) {
      child = BooruRawImage(
        dio: ref.watch(coverDioProvider),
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

    final isLoading =
        widget.tag != null && ref.watch(loadingPictureProvider) == widget.tag;
    final content = PictureMenu(
      tag: widget.tag,
      isTitle: widget.isTitle,
      cover: widget.cover,
      child: Stack(
        fit: StackFit.expand,
        children: [
          child,
          if (isLoading)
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
