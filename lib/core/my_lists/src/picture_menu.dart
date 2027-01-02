// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../images/booru_image.dart';
import '../../images/providers.dart';
import '../../multi_search/routes.dart';
import '../../multi_search/types.dart';
import '../../multi_search/widgets.dart';
import '../../posts/post/types.dart';
import 'locked_pictures.dart';
import 'picture_finder.dart';
import 'picture_picker.dart';
import 'picture_settings.dart';
import 'tag_picture.dart';
import 'tag_queries.dart';
import 'tag_query_dialog.dart';

/// The tag whose post is being loaded for something the user chose.
final loadingPictureProvider = StateProvider.autoDispose<String?>((_) => null);

/// The menu of a picture, for what can be done with it and the post it's from.
class PictureMenu extends ConsumerStatefulWidget {
  const PictureMenu({
    required this.tag,
    required this.isTitle,
    required this.child,
    this.cover,
    super.key,
  });

  /// Null for titles without one.
  final String? tag;
  final bool isTitle;

  /// Of a title, if it isn't the one the lists have for the tag.
  final String? cover;
  final Widget child;

  @override
  ConsumerState<PictureMenu> createState() => _PictureMenuState();
}

class _PictureMenuState extends ConsumerState<PictureMenu> {
  ({SitePicture picture, Future<MultiSearchPost?> post})? _source;

  /// Starts when the menu opens, to be ready when something is chosen. Null if
  /// the post is gone or the site can't be asked.
  Future<MultiSearchPost?> _postOf(SitePicture picture) {
    if (_source case final source? when source.picture == picture) {
      return source.post;
    }

    final post = _load(picture);
    _source = (picture: picture, post: post);
    return post;
  }

  Future<MultiSearchPost?> _load(SitePicture picture) async {
    PostCopy? source;
    try {
      source = await ref.read(pictureSourceProvider)(picture);
    } catch (_) {
      // Told when something is chosen.
    }
    if (source == null) {
      // It may work the next time.
      if (_source?.picture == picture) _source = null;
      return null;
    }
    return MultiSearchPost(id: 0, primary: source, sites: [source.site]);
  }

  Future<void> _withPost(
    SitePicture picture,
    void Function(MultiSearchPost post) run,
  ) async {
    final loading = ref.read(loadingPictureProvider.notifier);
    if (loading.state != null) return;

    loading.state = widget.tag;
    final post = await _postOf(picture);
    if (loading.mounted) loading.state = null;
    // The user may have gone elsewhere meanwhile.
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return;

    if (post == null) {
      Kurumi.showErrorToast(context, context.t.my_lists.pictures.open_failed);
      return;
    }
    run(post);
  }

  void _reject(String tag, SitePicture picture) {
    final pictures = ref.read(tagPicturesProvider.notifier);
    final locks = ref.read(lockedPicturesProvider.notifier);
    final wasLocked = ref.read(lockedPicturesProvider)[tag] == picture;
    unawaited(pictures.reject(tag, picture));

    final colors = Theme.of(context).colorScheme;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          persist: false,
          behavior: SnackBarBehavior.floating,
          backgroundColor: colors.inverseSurface,
          content: Text(
            context.t.my_lists.pictures.rejected,
            style: TextStyle(color: colors.onInverseSurface),
          ),
          action: SnackBarAction(
            label: context.t.favorite_tags.undo,
            textColor: colors.onInverseSurface,
            onPressed: () async {
              await pictures.allow(tag, picture);
              if (wasLocked) await locks.lock(tag, picture);
            },
          ),
        ),
      );
  }

  Future<void> _askQuery(String tag) async {
    final queries = ref.read(tagQueriesProvider.notifier);
    final pictures = ref.read(tagPicturesProvider.notifier);
    final own = ref.read(tagQueriesProvider)[tag];
    final answer = await showTagQueryDialog(
      context,
      tag: tag,
      // What is searched for now, to start from.
      initialQuery: ref
          .read(tagPictureSettingsProvider(tag))
          .searchFor(kPictureTag),
      canReset: own != null,
    );
    if (answer == null || answer.query == own) return;

    await queries.set(tag, answer.query);
    await pictures.lookAgain(tag);
  }

  void _toggleLock(String tag, SitePicture picture, {required bool isLocked}) {
    final locks = ref.read(lockedPicturesProvider.notifier);
    final t = context.t.my_lists.pictures;
    unawaited(isLocked ? locks.unlock([tag]) : locks.lock(tag, picture));
    Kurumi.showSuccessToast(
      context,
      isLocked ? t.unlocked : t.locked,
      duration: KurumiDurations.shortToast,
    );
  }

  List<Widget> _items(BuildContext menuContext) {
    final t = context.t.my_lists.pictures;
    final tag = widget.tag;
    final found = ref.read(tagPicturesProvider)[tag];
    final isLocked = ref.read(lockedPicturesProvider).containsKey(tag);
    final cover = widget.isTitle && !(isLocked && found != null)
        ? widget.cover ?? ref.read(titleCoversProvider)[tag]
        : null;
    final picture = cover == null ? found : null;

    return [
      if (cover != null)
        KurumiContextMenuTile(
          title: t.view,
          onTap: () => unawaited(
            showDialog<void>(
              context: context,
              builder: (_) => _CoverDialog(url: cover),
            ),
          ),
        ),
      if (picture != null) ...[
        KurumiContextMenuTile(
          title: t.view,
          onTap: () => unawaited(
            _withPost(
              picture,
              (post) => goToMultiSearchDetailsPage(
                ref,
                feed: FixedPostFeed([post]),
                index: 0,
                thumbnailUrl: picture.url,
              ),
            ),
          ),
        ),
        _PostTiles(
          post: _postOf(picture),
          commands: MultiSearchCommands(context, ref),
          withPost: (run) => unawaited(_withPost(picture, run)),
        ),
        const KurumiContextMenuDivider(),
        if (tag != null)
          KurumiContextMenuTile(
            title: isLocked ? t.unlock : t.lock,
            onTap: () => _toggleLock(tag, picture, isLocked: isLocked),
          ),
        if (tag != null)
          KurumiContextMenuTile(
            title: widget.isTitle ? t.reject_title : t.reject_character,
            onTap: () => _reject(tag, picture),
          ),
      ],
      if (tag != null) ...[
        KurumiContextMenuTile(
          title: t.choose,
          onTap: () => unawaited(showPicturePicker(context, tag)),
        ),
        KurumiContextMenuTile(
          title: t.tag_query,
          onTap: () => unawaited(_askQuery(tag)),
        ),
        KurumiContextMenuTile(
          title: t.search,
          onTap: () => goToMultiSearchPage(
            ref,
            query: ref.read(tagPictureSettingsProvider(tag)).searchFor(tag),
          ),
        ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) =>
      widget.tag == null && widget.cover == null
      ? widget.child
      : KurumiContextMenu(menuItemsBuilder: _items, child: widget.child);
}

/// There from the start, so the menu doesn't change its size. What they say
/// follows once the post is loaded.
class _PostTiles extends ConsumerWidget {
  const _PostTiles({
    required this.post,
    required this.commands,
    required this.withPost,
  });

  final Future<MultiSearchPost?> post;
  final MultiSearchCommands commands;
  final void Function(void Function(MultiSearchPost post) run) withPost;

  @override
  Widget build(BuildContext context, WidgetRef ref) => FutureBuilder(
    future: post,
    builder: (context, snapshot) => Consumer(
      builder: (context, ref, _) {
        final t = context.t.post;
        final marks = switch (snapshot.data) {
          null => (favorite: false, bookmarked: false, hidden: false),
          final post => ref.watchMarks(post, load: true),
        };

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            KurumiContextMenuTile(
              title: context.t.download.download,
              onTap: () =>
                  withPost((post) => unawaited(commands.download(post))),
            ),
            KurumiContextMenuTile(
              title: marks.bookmarked
                  ? t.detail.remove_from_bookmark
                  : t.detail.add_to_bookmark,
              onTap: () => withPost(
                (post) => unawaited(
                  commands.toggleBookmark(post, bookmarked: marks.bookmarked),
                ),
              ),
            ),
            KurumiContextMenuTile(
              title: marks.favorite ? t.action.unfavorite : t.action.favorite,
              onTap: () => withPost(
                (post) => unawaited(
                  commands.toggleFavorite(post, favorite: marks.favorite),
                ),
              ),
            ),
            KurumiContextMenuTile(
              title: marks.hidden ? t.action.unhide : t.action.hide,
              onTap: () => withPost(
                (post) => commands.toggleHidden(post, hidden: marks.hidden),
              ),
            ),
          ],
        );
      },
    ),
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
          dio: ref.watch(coverDioProvider),
          imageUrl: url,
          imageCacheManager: ref.watch(defaultImageCacheManagerProvider),
          aspectRatio: null,
          fit: BoxFit.contain,
        ),
      ),
    ),
  );
}
