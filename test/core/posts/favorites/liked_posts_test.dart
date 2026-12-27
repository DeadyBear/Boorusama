// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

// Project imports:
import 'package:boorusama/core/account_sync/providers.dart';
import 'package:boorusama/core/account_sync/types.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/cache/providers.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/manage/providers.dart';
import 'package:boorusama/core/posts/favorites/providers.dart';
import 'package:boorusama/core/posts/favorites/src/data/providers.dart';
import 'package:boorusama/core/posts/favorites/types.dart';
import 'package:boorusama/foundation/loggers.dart';

import '../../../support/boorusama_test_runtime.dart';
import '../../../support/fakes/test_post.dart';

BooruConfig _site(BooruType type) => BooruConfig.fromJson({
  ...BooruConfig.defaultConfig(
    booruType: type,
    url: 'https://site.test/',
    customDownloadFileNameFormat: null,
  ).toJson(),
  'id': 1,
  'name': 'Site',
  'login': '42',
  'apiKey': 'key',
});

void main() {
  late MemoryMiscDataStore store;
  late _Site remote;
  final site = _site(BooruType.gelbooru);

  setUp(() {
    store = MemoryMiscDataStore();
    remote = _Site();
  });

  ProviderContainer open([BooruConfig? config]) {
    final container = ProviderContainer(
      overrides: [
        miscDataStoreProvider.overrideWithValue(store),
        loggerProvider.overrideWithValue(
          MultiChannelLogger(loggers: const []),
        ),
        booruConfigProvider.overrideWith(() => _Profiles([config ?? site])),
        syncSiteProvider.overrideWith((_, _) => remote),
        syncDelayProvider.overrideWithValue((_) async => remote.onWait?.call()),
        favoriteRepoProvider.overrideWith(
          (_, _) => FavoriteRepositoryBuilder(
            add: (_) async => AddFavoriteStatus.success,
            remove: (_) async => true,
            isFavorited: (_) => false,
            canFavorite: () => true,
          ),
        ),
      ],
    );
    return container;
  }

  Set<int> likedIn(ProviderContainer container, [BooruConfig? config]) => {
    for (final MapEntry(:key, :value)
        in container.read(favoritesProvider((config ?? site).auth)).entries)
      if (value) key,
  };

  Future<void> close(ProviderContainer container) async {
    container.dispose();
    await pumpEventQueue();
  }

  test('remembers likes of sites that cannot be asked', () async {
    final first = open();
    final favorites = first.read(favoritesProvider(site.auth).notifier);
    await favorites.add(1);
    await favorites.add(2);
    await favorites.remove(1);
    // Looking a post up doesn't make the app forget it.
    await favorites.checkFavorites([2, 3]);
    favorites.preload([TestPost(id: 2)]);
    await close(first);

    final second = open();
    expect(likedIn(second), {2});
    second.dispose();

    final danbooru = _site(BooruType.danbooru);
    store = MemoryMiscDataStore();
    final other = open(danbooru);
    await other.read(favoritesProvider(danbooru.auth).notifier).add(1);
    await close(other);
    expect(likedIn(open(danbooru), danbooru), isEmpty);
  });

  test('starts with the likes the last sync read', () async {
    await SyncStore(store).saveLikes(1, 1, [(postId: 5, md5: null)]);
    await SyncStore(store).saveLikes(1, 2, [(postId: 6, md5: null)]);
    expect(likedIn(open()), {5, 6});
  });

  test('imports all likes, then only looks for new ones', () async {
    remote.pages = [
      [9, 8],
      [7, 6],
    ];
    final container = open();
    final favorites = container.read(favoritesProvider(site.auth).notifier);
    // One that was unliked in a browser.
    await favorites.add(6);
    await favorites.add(3);
    // And one that is liked while it runs.
    var waited = false;
    remote.onWait = () {
      if (waited) return;
      waited = true;
      favorites.add(20);
    };
    final import = container.read(likesImportProvider(1).notifier);
    await import.start();

    expect(container.read(likesImportProvider(1)), (
      running: false,
      read: 4,
      failed: false,
    ));
    expect(likedIn(container), {9, 8, 7, 6, 20});
    final account = likesAccountOf(site.auth)!;
    expect(container.read(likedPostsProvider(account)).complete, isTrue);

    // Not again so soon.
    remote.requests = 0;
    await import.catchUp();
    expect(remote.requests, 0);
  });

  test('keeps the likes when the site has trouble', () async {
    final container = open();
    final favorites = container.read(favoritesProvider(site.auth).notifier);
    for (var i = 1; i <= 9; i++) {
      await favorites.add(i);
    }
    final import = container.read(likesImportProvider(1).notifier);

    remote.pages = [];
    await import.start();
    expect(container.read(likesImportProvider(1)).failed, isTrue);
    expect(likedIn(container), hasLength(9));

    // Much shorter than before.
    remote.pages = [
      [1],
    ];
    await import.start();
    expect(likedIn(container), hasLength(9));

    remote
      ..pages = [
        [10],
      ]
      ..failures = [
        const SyncFailure(SyncFailureReason.rateLimited),
      ];
    await import.start();
    expect(likedIn(container), contains(10));

    remote.failures = [const SyncFailure(SyncFailureReason.unauthorized)];
    await import.start();
    expect(container.read(likesImportProvider(1)).failed, isTrue);
    expect(likedIn(container), hasLength(10));
  });

  test('can be stopped and keeps what it read', () async {
    remote.pages = [
      [1],
      [2],
      [3],
    ];
    final container = open();
    final import = container.read(likesImportProvider(1).notifier);
    remote.onWait = import.stop;
    await import.start();
    expect(container.read(likesImportProvider(1)).running, isFalse);
    expect(likedIn(container), {1});
    expect(
      container.read(likedPostsProvider(likesAccountOf(site.auth)!)).complete,
      isFalse,
    );
  });
}

class _Site extends Fake implements SyncSite {
  var pages = <List<int>>[];
  var failures = <SyncFailure>[];
  var requests = 0;
  void Function()? onWait;

  @override
  Duration get pace => Duration.zero;

  @override
  Future<List<SyncItem>> likes(int page) async {
    requests++;
    if (failures.isNotEmpty) throw failures.removeLast();
    return [
      if (page <= pages.length)
        for (final id in pages[page - 1]) (postId: id, md5: null),
    ];
  }
}

class _Profiles extends BooruConfigNotifier {
  _Profiles(this.profiles) : super(initialConfigs: profiles);

  final List<BooruConfig> profiles;

  @override
  List<BooruConfig> build() => profiles;
}
