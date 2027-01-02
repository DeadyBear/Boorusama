// Dart imports:
import 'dart:async';
import 'dart:collection';
import 'dart:convert';

// Package imports:
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../cache/providers.dart';
import '../../images/booru_image.dart';
import '../../images/manual_loading.dart';
import '../../images/providers.dart';
import '../../developer_options/providers.dart';
import 'my_lists.dart';
import 'title_matcher.dart';

const _kStoreKey = 'character_pictures';
const _kMaxSaved = 1000;
const _kMaxRequests = 2;

/// Those that are only scrolled past aren't asked for.
const _kDelay = Duration(milliseconds: 300);

/// Addresses of pictures by tag. Saved, so each is only asked for once. Empty
/// if there is no picture, which isn't saved as there may be one later.
final tagPicturesProvider =
    NotifierProvider<TagPicturesNotifier, Map<String, String>>(
      TagPicturesNotifier.new,
    );

class TagPicturesNotifier extends Notifier<Map<String, String>> {
  final _waiting = Queue<String>();
  final _asked = <String>{};
  var _running = 0;
  var _disposed = false;

  @override
  Map<String, String> build() {
    _disposed = false;
    ref.onDispose(() => _disposed = true);

    final saved = ref.watch(miscDataStoreProvider).get(_kStoreKey);
    try {
      return switch (saved == null ? null : jsonDecode(saved)) {
        final Map json => {
          for (final MapEntry(:key, :value) in json.entries)
            if (key is String && value is String) key: value,
        },
        _ => const {},
      };
    } on FormatException {
      return const {};
    }
  }

  void load(String tag) {
    if (state.containsKey(tag) || !_asked.add(tag)) return;

    // Those on screen now come before those that were.
    _waiting.addFirst(tag);
    unawaited(_next());
  }

  Future<void> _next() async {
    final lookup = ref.read(tagPictureLookupProvider);
    if (lookup == null || _running >= _kMaxRequests || _waiting.isEmpty) return;

    final tag = _waiting.removeFirst();
    _running++;
    try {
      final url = await lookup.find(tag);
      if (!_disposed) await _save(tag, url ?? '');
    } catch (_) {
      // May work when it's shown again.
      _asked.remove(tag);
    } finally {
      _running--;
    }
    if (!_disposed) unawaited(_next());
  }

  Future<void> _save(String tag, String url) {
    state = {...state, tag: url};
    final found = state.entries.where((e) => e.value.isNotEmpty).toList();

    return ref
        .read(miscDataStoreProvider)
        .put(
          _kStoreKey,
          jsonEncode(
            Map.fromEntries(
              found.skip((found.length - _kMaxSaved).clamp(0, found.length)),
            ),
          ),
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
    final url = ref.watch(
      tagPicturesProvider.select((e) => e[widget.tag] ?? ''),
    );
    final auth = ref.watch(tagPictureLookupProvider)?.auth;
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
    } else if (cover == null && url.isNotEmpty && auth != null) {
      child = BooruImage(
        config: auth,
        imageUrl: url,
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

    return size == null
        ? SizedBox.expand(child: child)
        : SizedBox.square(dimension: size, child: child);
  }
}
