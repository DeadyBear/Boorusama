// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

// Project imports:
import 'package:boorusama/core/blacklists/providers.dart';
import 'package:boorusama/core/blacklists/types.dart';
import 'package:boorusama/core/bookmarks/providers.dart';
import 'package:boorusama/core/bookmarks/types.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/cache/providers.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/manage/providers.dart';
import 'package:boorusama/core/following/providers.dart';
import 'package:boorusama/core/my_lists/src/bookmark_stats.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:boorusama/core/tags/categories/types.dart';
import 'package:boorusama/core/tags/local/providers.dart';
import 'package:boorusama/core/tags/local/src/data/repo_empty.dart';
import 'package:boorusama/core/tags/local/types.dart';
import 'package:boorusama/core/tags/tag/providers.dart';
import 'package:boorusama/core/tags/tag/types.dart';
import 'package:boorusama/foundation/loggers.dart';
import 'package:foundation/foundation.dart';

import '../../support/boorusama_test_runtime.dart';

final _now = DateTime(2026, 12, 27);

Bookmark _bookmark(
  int id,
  Set<String> tags, {
  int daysAgo = 0,
  String md5 = '',
}) => Bookmark(
  id: id,
  booruId: 1,
  createdAt: _now.subtract(Duration(days: daysAgo)),
  updatedAt: _now,
  thumbnailUrl: '',
  sampleUrl: '',
  originalUrl: 'https://a.test/$id.jpg',
  sourceUrl: '',
  width: 1,
  height: 1,
  md5: md5,
  tags: tags,
  realSourceUrl: null,
  format: null,
  imageUrlResolver: const DefaultImageUrlResolver(),
  postId: id,
  metadata: const {},
);

BooruConfig _site(int id, BooruType type) => BooruConfig.fromJson({
  ...BooruConfig.defaultConfig(
    booruType: type,
    url: 'https://site$id.test/',
    customDownloadFileNameFormat: null,
  ).toJson(),
  'id': id,
  'name': 'Site $id',
});

void main() {
  test('prefers artists that were bookmarked often and recently', () {
    const md5 = '0cc175b9c0f1b6a831c399e269772661';
    final ranked = rankBookmarkTags([
      _bookmark(1, {'old one'}, daysAgo: 2000),
      _bookmark(2, {'old one'}, daysAgo: 2000),
      _bookmark(3, {'new_one'}),
      _bookmark(4, {'new_one'}),
      // The same image from two sites.
      _bookmark(5, {'copied'}, md5: md5),
      _bookmark(6, {'Copied'}, md5: md5.toUpperCase()),
    ], _now);

    expect(ranked.map((e) => (e.name, e.count)), [
      ('new_one', 2),
      ('old_one', 2),
      ('copied', 1),
    ]);
  });

  group('suggestions', () {
    late List<(String, Set<String>)> lookups;
    late _TagCache cache;
    var down = false;

    ProviderContainer container(List<Bookmark> bookmarks) {
      lookups = [];
      final container = ProviderContainer(
        overrides: [
          miscDataStoreProvider.overrideWithValue(MemoryMiscDataStore()),
          loggerProvider.overrideWithValue(
            MultiChannelLogger(loggers: const []),
          ),
          bookmarkRepoProvider.overrideWith(
            (_) async => _Bookmarks(bookmarks),
          ),
          globalBlacklistedTagsProvider.overrideWith(_NoBlacklist.new),
          booruConfigProvider.overrideWith(
            () => _Profiles([
              _site(1, BooruType.danbooru),
              _site(2, BooruType.gelbooru),
            ]),
          ),
          tagCacheRepositoryProvider.overrideWith((_) async => cache),
          tagRepoProvider.overrideWith(
            (ref, config) => TagRepositoryBuilder(
              getTags: (tags, page, {cancelToken}) async {
                lookups.add((config.url, tags));
                if (down) throw Exception('down');
                // The second site knows more artists.
                final artists = {
                  'someone',
                  'banned_artist',
                  if (config.url.contains('site2')) 'other',
                };
                return [
                  for (final tag in tags)
                    if (artists.contains(tag) || tag.startsWith('by_'))
                      Tag.noCount(name: tag, category: TagCategory.artist())
                    else if (tag.startsWith('chara_'))
                      Tag.noCount(name: tag, category: TagCategory.character())
                    else if (tag.startsWith('series_') || tag == 'original')
                      Tag.noCount(name: tag, category: TagCategory.copyright())
                    else if (tag == '1girl')
                      Tag.noCount(name: tag, category: TagCategory.general()),
                ];
              },
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    Future<ArtistSuggestions> suggest(
      ProviderContainer container, {
      bool keep = false,
    }) async {
      ArtistSuggestions? last;
      final subscription = container.listen(
        artistSuggestionsProvider,
        (_, next) => last = next.valueOrNull,
        fireImmediately: true,
      );
      while (last?.done != true) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      if (!keep) subscription.close();
      return last!;
    }

    setUp(() {
      cache = _TagCache();
      down = false;
    });

    test('are the artists among the bookmarked tags', () async {
      final bookmarks = [
        _bookmark(1, {'1girl', 'someone', 'banned_artist'}),
        _bookmark(2, {'1girl', 'someone', 'nobody_knows'}),
        _bookmark(3, {'1girl', 'other'}),
      ];
      final first = container(bookmarks);
      final result = await suggest(first);

      expect(result.artists, const [
        ArtistSuggestion('someone', bookmarks: 2),
        ArtistSuggestion('other', bookmarks: 1),
      ]);
      expect(result.incomplete, isFalse);
      expect(lookups.map((e) => e.$1), [
        'https://site1.test/',
        'https://site2.test/',
      ]);
      // Only what the first site didn't know.
      expect(lookups.last.$2, {'other', 'nobody_knows'});

      // Nothing is asked twice, and followed artists aren't suggested.
      final second = container(bookmarks);
      await second.read(followedArtistsProvider.notifier).follow(['someone']);
      await second.read(dismissedArtistsProvider.notifier).add('nobody');
      expect((await suggest(second)).artists.map((e) => e.name), ['other']);
      expect(lookups, isEmpty);
    });

    test('the most bookmarked of each kind are counted', () async {
      final bookmarks = [
        // Recent ones don't count more here.
        for (var i = 0; i < 3; i++)
          _bookmark(i, {
            '1girl',
            'chara_a',
            'series_a',
            'original',
            'someone',
          }, daysAgo: 2000),
        for (var i = 3; i < 5; i++) _bookmark(i, {'1girl', 'chara_b', 'other'}),
        _bookmark(5, {'chara_once'}),
      ];
      final box = container(bookmarks);
      BookmarkStats? last;
      box.listen(
        bookmarkStatsProvider,
        (_, next) => last = next.valueOrNull,
        fireImmediately: true,
      );
      while (last?.done != true) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }

      expect(last!.tags[StatKind.characters], [
        (tag: 'chara_a', count: 3),
        (tag: 'chara_b', count: 2),
      ]);
      expect(last!.tags[StatKind.titles], [(tag: 'series_a', count: 3)]);
      expect(last!.tags[StatKind.artists], [
        (tag: 'someone', count: 3),
        (tag: 'other', count: 2),
      ]);
      expect(last!.hasMore, isFalse);
    });

    test('say when tags could not be looked up, and ask again later', () async {
      final bookmarks = [
        _bookmark(1, {'someone', for (var i = 0; i < 30; i++) 'tag_$i'}),
      ];
      down = true;
      final result = await suggest(container(bookmarks));
      expect(result.artists, isEmpty);
      expect(result.incomplete, isTrue);
      expect(lookups, hasLength(2));

      down = false;
      final later = await suggest(container(bookmarks));
      expect(later.artists.single.name, 'someone');
    });

    test('come a page at a time', () async {
      // Each is bookmarked more often than the next.
      final bookmarks = [
        for (var i = 0; i < 70; i++)
          _bookmark(i, {for (var j = 0; j <= i; j++) 'by_$j'}),
      ];
      final box = container(bookmarks);
      final states = <ArtistSuggestions>[];
      box.listen(artistSuggestionsProvider, (_, next) {
        if (next.valueOrNull case final value?) states.add(value);
      });
      Future<ArtistSuggestions> page() async {
        while (states.lastOrNull?.done != true) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        final last = states.last;
        states.clear();
        return last;
      }

      final first = await page();
      expect(first.artists, hasLength(30));
      expect(first.artists.first.name, 'by_0');
      expect(first.hasMore, isTrue);
      expect(first.incomplete, isFalse);
      final asked = lookups.length;

      box.read(suggestionPagerProvider).loadMore();
      final second = await page();
      expect(second.artists, hasLength(60));
      expect(second.artists.take(30), first.artists);
      // They were known already.
      expect(lookups, hasLength(asked));

      box.read(suggestionPagerProvider).loadMore();
      final third = await page();
      expect(third.artists, hasLength(70));
      expect(third.hasMore, isFalse);
    });

    test('try again after a failure when asked for more', () async {
      down = true;
      final box = container([
        _bookmark(1, {'someone', for (var i = 0; i < 30; i++) 'tag_$i'}),
      ]);
      expect((await suggest(box, keep: true)).hasMore, isTrue);

      down = false;
      box.read(suggestionPagerProvider).loadMore();
      while (box.read(artistSuggestionsProvider).valueOrNull?.artists.isEmpty ??
          true) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(
        box.read(artistSuggestionsProvider).value!.artists.single.name,
        'someone',
      );
    });
  });
}

class _TagCache extends EmptyTagCacheRepository {
  final _tags = <(String, String), String>{};

  @override
  Future<void> saveTagsBatch(List<TagInfo> tagInfos) async {
    for (final tag in tagInfos) {
      _tags[(tag.siteHost, tag.tagName)] = tag.category;
    }
  }

  @override
  Future<TagResolutionResult> resolveTags(
    String siteHost,
    List<String> tagNames,
  ) async => TagResolutionResult(
    found: [
      for (final tag in tagNames)
        if (_tags[(siteHost, tag)] case final category?)
          CachedTag(siteHost: siteHost, tagName: tag, category: category),
    ],
    missing: const [],
  );
}

class _Bookmarks extends Fake implements BookmarkRepository {
  _Bookmarks(this.bookmarks);

  final List<Bookmark> bookmarks;

  @override
  BookmarksOrError getAllBookmarks({
    required ImageUrlResolver Function(int? booruId) imageUrlResolver,
  }) => TaskEither.right(bookmarks);
}

class _NoBlacklist extends GlobalBlacklistedTagsNotifier {
  @override
  Future<IList<BlacklistedTag>> build() async => const IList.empty();
}

class _Profiles extends BooruConfigNotifier {
  _Profiles(this.profiles) : super(initialConfigs: profiles);

  final List<BooruConfig> profiles;

  @override
  List<BooruConfig> build() => profiles;
}
