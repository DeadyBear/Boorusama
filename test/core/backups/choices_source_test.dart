// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/shelf.dart' as shelf;

// Project imports:
import 'package:boorusama/core/backups/sources/providers.dart';
import 'package:boorusama/core/blacklists/providers.dart';
import 'package:boorusama/core/cache/providers.dart';
import 'package:boorusama/core/following/providers.dart';
import 'package:boorusama/core/image_search/providers.dart';
import 'package:boorusama/core/multi_search/providers.dart';
import 'package:boorusama/core/multi_search/types.dart';
import 'package:boorusama/core/multi_search/widgets.dart';
import 'package:boorusama/core/my_lists/providers.dart';
import 'package:boorusama/core/save_everywhere/providers.dart';
import 'package:boorusama/foundation/filesystem.dart';
import 'package:boorusama/foundation/info/package_info.dart';

import '../../support/boorusama_test_runtime.dart';

void main() {
  test('moves choices to another device', () async {
    final files = MemoryAppFileSystem();
    ProviderContainer device() {
      final container = ProviderContainer(
        overrides: [
          appVersionProvider.overrideWithValue(null),
          appFileSystemProvider.overrideWithValue(files),
          miscDataStoreProvider.overrideWithValue(MemoryMiscDataStore()),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    final old = device();
    await old
        .read(multiSearchBlacklistChoicesProvider.notifier)
        .set(const GlobalBlacklist(), enabled: false);
    await old
        .read(multiSearchThumbnailActionsProvider.notifier)
        .setFirst(MultiSearchThumbnailAction.hide);
    await old
        .read(translationSettingsProvider.notifier)
        .setEnabled(enabled: false);
    await old
        .read(saveEverywhereSettingsProvider.notifier)
        .save(const SaveEverywhereSettings(automatic: true, siteIds: {2}));
    await old.read(disabledBlacklistTagsProvider.notifier).disable(['cat']);
    await old.read(followingSettingsProvider.notifier).markSeen(
      FeedKind.artists,
      {'a.test': 5},
    );
    await old.read(sauceNaoKeyProvider.notifier).save('private');
    await old.read(malClientIdProvider.notifier).save('private');

    final lists = old.read(myListsProvider.notifier);
    await lists.create(
      'Anime',
      source: const ListSource(
        service: ListService.mal,
        user: 'someone',
        statuses: {AnimeStatus.completed},
      ),
    );
    await lists.takeOver(1, 'mal:someone', [
      (
        id: '1',
        name: 'Attack on Titan',
        otherNames: const ['進撃の巨人'],
        status: AnimeStatus.completed,
        isMusic: false,
        cover: 'https://a.test/1.jpg',
      ),
    ]);
    await lists.create('Games');
    await lists.addTitles(2, ['Elden Ring', 'Monster']);
    await lists.setTags('eldenring', ['elden_ring']);
    await lists.setTags('monster', ['monster_(manga)']);
    await lists.setEnabled(2, {'eldenring'}, enabled: false);
    await lists.removeTitle(2, 'monster');
    await lists.setCompact(2, compact: true);
    await old
        .read(listFavoritesProvider.notifier)
        .set(
          FavoriteKind.characters,
          ListFavorite.character('saber_(fate)'),
          isFavorite: true,
        );
    final filter = old.read(myListsFilterProvider.notifier);
    await filter.select(2, selected: true);
    await filter.setEnabled(enabled: true);

    final response = await old
        .read(choicesBackupSourceProvider)
        .capabilities
        .server
        .export(shelf.Request('GET', Uri.parse('https://a.test/choices')));
    final exported = await response.readAsString();
    expect(exported, isNot(contains('private')));
    await files.writeString('/choices.json', exported);

    final fresh = device();
    // Read before, so it has to notice.
    expect(fresh.read(disabledBlacklistTagsProvider), isEmpty);
    expect(fresh.read(saveEverywhereSettingsProvider), isNull);
    expect(fresh.read(myListsProvider).lists, isEmpty);
    expect(fresh.read(myListsFilterProvider).enabled, isFalse);
    final import = await fresh
        .read(choicesBackupSourceProvider)
        .capabilities
        .file!
        .prepareImport('/choices.json', null);
    await import.executeImport();

    expect(fresh.read(multiSearchBlacklistChoicesProvider), {'global': false});
    expect(
      fresh.read(multiSearchThumbnailActionsProvider).first,
      MultiSearchThumbnailAction.hide,
    );
    expect(fresh.read(translationSettingsProvider).enabled, isFalse);
    expect(
      fresh.read(saveEverywhereSettingsProvider),
      const SaveEverywhereSettings(automatic: true, siteIds: {2}),
    );
    expect(fresh.read(disabledBlacklistTagsProvider), {'cat'});
    expect(fresh.read(followingSettingsProvider).seen, {'a.test': 5});
    // With tags, switches, sources, and the tags of removed titles.
    expect(fresh.read(myListsProvider), old.read(myListsProvider));
    expect(fresh.read(myListsProvider).lists, hasLength(2));
    expect(fresh.read(myListsProvider).known['monster'], ['monster_(manga)']);
    expect(fresh.read(myListsFilterProvider), old.read(myListsFilterProvider));
    expect(
      fresh.read(listFavoritesProvider)[FavoriteKind.characters]!.single.tag,
      'saber_(fate)',
    );
    expect(fresh.read(malClientIdProvider), isNull);
  });
}
