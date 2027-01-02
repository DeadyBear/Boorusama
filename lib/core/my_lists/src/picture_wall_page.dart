// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../cache/providers.dart';
import '../../multi_search/routes.dart';
import 'list_favorites.dart';
import 'picture_settings_sheet.dart';
import 'routes.dart';
import 'tag_picture.dart';

const kWallColumnsKey = 'my_lists_wall_columns';
const _kColumns = [2, 3, 4];

/// How many pictures are next to each other.
final wallColumnsProvider = NotifierProvider<WallColumnsNotifier, int>(
  WallColumnsNotifier.new,
);

class WallColumnsNotifier extends Notifier<int> {
  @override
  int build() {
    final saved = ref.watch(miscDataStoreProvider).get(kWallColumnsKey);
    final columns = int.tryParse(saved ?? '');
    return _kColumns.contains(columns) ? columns! : _kColumns.first;
  }

  Future<void> next() {
    state = _kColumns[(_kColumns.indexOf(state) + 1) % _kColumns.length];
    return ref.read(miscDataStoreProvider).put(kWallColumnsKey, '$state');
  }
}

/// The favorites as large pictures.
class PictureWallPage extends ConsumerWidget {
  const PictureWallPage({required this.kind, super.key});

  /// The one that is shown first.
  final FavoriteKind kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.my_lists;

    return DefaultTabController(
      length: _kTabs.length,
      initialIndex: _kTabs.indexOf(kind),
      child: Scaffold(
        appBar: AppBar(
          title: Text(t.wall.title),
          actions: [
            IconButton(
              tooltip: t.wall.size,
              onPressed: () =>
                  unawaited(ref.read(wallColumnsProvider.notifier).next()),
              icon: const KurumiIcon(KurumiIcons.dashboard),
            ),
            const PictureSettingsButton(),
          ],
          bottom: TabBar(
            tabAlignment: TabAlignment.fill,
            tabs: [
              for (final kind in _kTabs)
                Tab(
                  text: switch (kind) {
                    FavoriteKind.characters => t.find_all.characters,
                    FavoriteKind.titles => t.find_all.titles,
                  },
                ),
            ],
          ),
        ),
        body: TabBarView(
          children: [for (final kind in _kTabs) _Wall(kind: kind)],
        ),
      ),
    );
  }
}

const _kTabs = [FavoriteKind.characters, FavoriteKind.titles];

class _Wall extends ConsumerWidget {
  const _Wall({required this.kind});

  final FavoriteKind kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.my_lists.favorites;
    final favorites = ref.watch(listFavoritesProvider.select((e) => e[kind]!));
    final columns = ref.watch(wallColumnsProvider);

    if (favorites.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            switch (kind) {
              FavoriteKind.characters => t.no_characters,
              FavoriteKind.titles => t.no_titles,
            },
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    return GridView.builder(
      padding: EdgeInsets.fromLTRB(
        8,
        8,
        8,
        MediaQuery.paddingOf(context).bottom + 8,
      ),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns,
        childAspectRatio: 0.7,
        crossAxisSpacing: 8,
        mainAxisSpacing: 8,
      ),
      itemCount: favorites.length,
      itemBuilder: (context, index) {
        final favorite = favorites[index];

        return _WallPicture(
          key: ValueKey(favorite.tag),
          kind: kind,
          favorite: favorite,
          onTap: () => switch (kind) {
            FavoriteKind.characters => goToMultiSearchPage(
              ref,
              query: favorite.tag,
            ),
            FavoriteKind.titles => goToTitleCharactersPage(ref, favorite),
          },
        );
      },
    );
  }
}

class _WallPicture extends StatelessWidget {
  const _WallPicture({
    required this.kind,
    required this.favorite,
    required this.onTap,
    super.key,
  });

  final FavoriteKind kind;
  final ListFavorite favorite;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(8),
    onTap: onTap,
    child: Stack(
      fit: StackFit.expand,
      children: [
        switch (kind) {
          FavoriteKind.characters => TagPicture.character(tag: favorite.tag),
          FavoriteKind.titles => TagPicture.title(tag: favorite.tag),
        },
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: const BoxDecoration(
                borderRadius: BorderRadius.vertical(bottom: Radius.circular(8)),
                // Readable on any picture.
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Colors.black87],
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 24, 8, 8),
                child: Text(
                  favorite.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(color: Colors.white),
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}
