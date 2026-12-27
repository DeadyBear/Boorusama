// Dart imports:
import 'dart:async';
import 'dart:convert';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../cache/providers.dart';
import '../../posts/details_parts/widgets.dart';
import '../../posts/listing/widgets.dart';
import '../../themes/theme/types.dart';
import 'multi_search_post.dart';
import 'multi_search_post_actions.dart';
import 'routes.dart';

const kMultiSearchThumbnailActionsKey = 'multi_search_thumbnail_actions';

enum MultiSearchThumbnailAction { favorite, bookmark, download, hide, artist }

/// The buttons on each image, the main one first. Two at most.
final multiSearchThumbnailActionsProvider =
    NotifierProvider<
      MultiSearchThumbnailActionsNotifier,
      List<MultiSearchThumbnailAction>
    >(MultiSearchThumbnailActionsNotifier.new);

class MultiSearchThumbnailActionsNotifier
    extends Notifier<List<MultiSearchThumbnailAction>> {
  @override
  List<MultiSearchThumbnailAction> build() => _decode(
    ref.watch(miscDataStoreProvider).get(kMultiSearchThumbnailActionsKey),
  );

  /// Without a [first] button there is no second one either.
  Future<void> setFirst(MultiSearchThumbnailAction? first) => _save([
    if (first != null) ...[
      first,
      for (final action in state.skip(1))
        if (action != first) action,
    ],
  ]);

  Future<void> setSecond(MultiSearchThumbnailAction? second) => _save([
    ...state.take(1),
    ?second,
  ]);

  Future<void> _save(List<MultiSearchThumbnailAction> actions) {
    state = actions;
    return ref
        .read(miscDataStoreProvider)
        .put(
          kMultiSearchThumbnailActionsKey,
          jsonEncode([for (final action in actions) action.name]),
        );
  }

  List<MultiSearchThumbnailAction> _decode(String? value) {
    const defaults = [MultiSearchThumbnailAction.favorite];
    if (value == null) return defaults;

    try {
      final names = MultiSearchThumbnailAction.values.asNameMap();
      return switch (jsonDecode(value)) {
        final List<dynamic> saved => [
          for (final name in saved) ?names[name],
        ],
        _ => defaults,
      };
    } on FormatException {
      return defaults;
    }
  }
}

/// The buttons the user picked, acting on every copy of the image.
class MultiSearchThumbnailButtons extends ConsumerWidget {
  const MultiSearchThumbnailButtons({required this.post, super.key});

  final MultiSearchPost post;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final actions = ref.watch(multiSearchThumbnailActionsProvider);
    if (actions.isEmpty) return const SizedBox.shrink();

    return ListenableBuilder(
      listenable: post.copies,
      builder: (context, _) => Consumer(
        builder: (context, ref, _) => ThumbnailActionGroup(
          children: [
            for (final action in actions) ?_button(context, ref, action),
          ],
        ),
      ),
    );
  }

  Widget? _button(
    BuildContext context,
    WidgetRef ref,
    MultiSearchThumbnailAction action,
  ) {
    final commands = MultiSearchCommands(context, ref);
    final marks = ref.watchMarks(post);
    final artist = _artist;
    if (action == MultiSearchThumbnailAction.artist && artist == null) {
      return null;
    }

    return _ThumbnailButton(
      key: ValueKey(action),
      tooltip: action.describe(context),
      icon: action.icon,
      active: switch (action) {
        MultiSearchThumbnailAction.favorite => marks.favorite,
        MultiSearchThumbnailAction.bookmark => marks.bookmarked,
        _ => false,
      },
      onPressed: () async {
        switch (action) {
          case MultiSearchThumbnailAction.favorite:
            await commands.toggleFavorite(post, favorite: marks.favorite);
          case MultiSearchThumbnailAction.bookmark:
            await commands.toggleBookmark(post, bookmarked: marks.bookmarked);
          case MultiSearchThumbnailAction.download:
            await commands.download(post);
          case MultiSearchThumbnailAction.hide:
            commands.toggleHidden(post, hidden: marks.hidden);
          case MultiSearchThumbnailAction.artist:
            goToMultiSearchPage(ref, query: artist);
        }
      },
    );
  }

  /// Not every site says which tags are artists.
  String? get _artist {
    for (final copy in post.copies.all) {
      final artists = copy.post.artistTags ?? const <String>{};
      final artist = chooseArtistTag(artists);
      // Tags such as banned_artist aren't one.
      if (artists.contains(artist)) return artist.replaceAll(' ', '_');
    }

    return null;
  }
}

extension on MultiSearchThumbnailAction {
  KurumiIconGlyph get icon => switch (this) {
    MultiSearchThumbnailAction.favorite => KurumiIcons.favorite,
    MultiSearchThumbnailAction.bookmark => KurumiIcons.bookmark,
    MultiSearchThumbnailAction.download => KurumiIcons.download,
    MultiSearchThumbnailAction.hide => KurumiIcons.hiddenLegacy,
    MultiSearchThumbnailAction.artist => KurumiIcons.person,
  };

  String describe(BuildContext context) => switch (this) {
    MultiSearchThumbnailAction.favorite => context.t.post.action.favorite,
    MultiSearchThumbnailAction.bookmark => context.t.post.action.bookmark,
    MultiSearchThumbnailAction.download => context.t.download.download,
    MultiSearchThumbnailAction.hide => context.t.post.action.hide,
    MultiSearchThumbnailAction.artist => context.t.post.action.view_artist,
  };
}

class _ThumbnailButton extends StatefulWidget {
  const _ThumbnailButton({
    required this.tooltip,
    required this.icon,
    required this.active,
    required this.onPressed,
    super.key,
  });

  final String tooltip;
  final KurumiIconGlyph icon;
  final bool active;
  final Future<void> Function() onPressed;

  @override
  State<_ThumbnailButton> createState() => _ThumbnailButtonState();
}

class _ThumbnailButtonState extends State<_ThumbnailButton> {
  /// Finding the other copies takes a moment, and a second tap would undo it.
  var _busy = false;

  Future<void> _press() async {
    setState(() => _busy = true);
    try {
      await widget.onPressed();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => IconButton(
    padding: const EdgeInsets.all(4),
    tooltip: widget.tooltip,
    style: IconButton.styleFrom(
      backgroundColor: context.extendedColorScheme.surfaceContainerOverlay,
      disabledBackgroundColor:
          context.extendedColorScheme.surfaceContainerOverlay,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
    onPressed: _busy ? null : _press,
    icon: _busy
        ? const SizedBox.square(
            dimension: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : KurumiIcon(
            widget.icon,
            size: 20,
            filled: widget.active,
            color: widget.active
                ? context.colors.upvoteColor
                : context.extendedColorScheme.onSurfaceContainerOverlay,
          ),
  );
}

Future<void> showMultiSearchThumbnailSheet(BuildContext context) =>
    Kurumi.showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const MultiSearchThumbnailSheet(),
    );

/// Picks the buttons on each image.
class MultiSearchThumbnailSheet extends ConsumerWidget {
  const MultiSearchThumbnailSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.multi_search.thumbnail_buttons;
    final listing = context.t.booru.listing;
    final theme = Theme.of(context);
    final actions = ref.watch(multiSearchThumbnailActionsProvider);
    final notifier = ref.watch(multiSearchThumbnailActionsProvider.notifier);
    final first = actions.firstOrNull;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(t.title, style: theme.textTheme.titleLarge),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Text(t.description, style: theme.textTheme.bodySmall),
            ),
            _ActionTile(
              title: listing.thumbnail_primary_action,
              value: first,
              options: MultiSearchThumbnailAction.values,
              onChanged: (value) => unawaited(notifier.setFirst(value)),
            ),
            KurumiGrayedOut(
              grayedOut: first == null,
              child: _ActionTile(
                title: listing.thumbnail_secondary_action,
                description: listing.thumbnail_secondary_action_description,
                value: actions.elementAtOrNull(1),
                options: [
                  for (final action in MultiSearchThumbnailAction.values)
                    if (action != first) action,
                ],
                onChanged: (value) => unawaited(notifier.setSecond(value)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.title,
    required this.value,
    required this.options,
    required this.onChanged,
    this.description,
  });

  final String title;
  final String? description;
  final MultiSearchThumbnailAction? value;
  final List<MultiSearchThumbnailAction> options;
  final ValueChanged<MultiSearchThumbnailAction?> onChanged;

  @override
  Widget build(BuildContext context) => ListTile(
    title: Text(title),
    subtitle: switch (description) {
      final text? => Text(text),
      null => null,
    },
    trailing: KurumiOptionDropDownButton<MultiSearchThumbnailAction?>(
      backgroundColor: Colors.transparent,
      alignment: AlignmentDirectional.centerStart,
      value: value,
      onChanged: onChanged,
      items: [
        for (final action in [null, ...options])
          DropdownMenuItem(
            value: action,
            child: Text(
              action?.describe(context) ?? context.t.post.action.none,
            ),
          ),
      ],
    ),
  );
}
