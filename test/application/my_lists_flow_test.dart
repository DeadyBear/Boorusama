// Dart imports:
import 'dart:convert';

// Flutter imports:
import 'package:flutter/services.dart';

// Package imports:
import 'package:flutter_test/flutter_test.dart';
import 'package:kurumi/material.dart';

// Project imports:
import 'package:boorusama/core/cache/providers.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/errors/types.dart';
import 'package:boorusama/core/images/booru_image.dart';
import 'package:boorusama/core/multi_search/src/multi_search_details_page.dart';
import 'package:boorusama/core/multi_search/src/multi_search_grid_item.dart';
import 'package:boorusama/core/multi_search/src/multi_search_page.dart';
import 'package:boorusama/core/multi_search/widgets.dart';
import 'package:boorusama/core/my_lists/providers.dart';
import 'package:boorusama/core/my_lists/src/backloggd.dart';
import 'package:boorusama/core/my_lists/src/backloggd_page.dart';
import 'package:boorusama/core/my_lists/src/tag_picture.dart';
import 'package:boorusama/core/my_lists/src/my_list_page.dart';
import 'package:boorusama/core/following/providers.dart';
import 'package:boorusama/core/my_lists/src/bookmark_stats.dart';
import 'package:boorusama/core/my_lists/src/bookmark_stats_page.dart';
import 'package:boorusama/core/my_lists/src/picture_wall_page.dart';
import 'package:boorusama/core/my_lists/src/picture_picker.dart';
import 'package:boorusama/core/my_lists/src/picture_settings_sheet.dart';
import 'package:boorusama/core/my_lists/src/picture_tile.dart';
import 'package:boorusama/core/my_lists/src/title_characters_page.dart';
import 'package:boorusama/core/my_lists/widgets.dart';
import 'package:boorusama/core/posts/hidden/providers.dart';
import 'package:boorusama/core/posts/rating/types.dart';
import 'package:boorusama/core/router.dart';

import '../support/fake_embedded_browser.dart';
import '../support/fakes/memory_app_file_system.dart';
import '../support/fakes/test_platform_services.dart';
import 'support/app_flow_finders.dart';
import 'support/fake_booru_backend.dart';
import 'support/headless_app_harness.dart';

TestPost _post(int id, Set<String> tags, {String md5 = ''}) =>
    TestPost(id: id, tags: tags, md5: md5);

ListedAnime _anime(
  String id,
  String name,
  List<String> otherNames, [
  AnimeStatus status = AnimeStatus.completed,
  bool isMusic = false,
]) => (
  id: id,
  name: name,
  otherNames: otherNames,
  status: status,
  isMusic: isMusic,
  cover: 'https://a.test/cover$id.jpg',
);

TestPost _picture(int id, String name) => TestPost(
  id: id,
  tags: const {'solo'},
  thumbnailImageUrl: 'https://a.test/$name.jpg',
);

Finder _image(String name) => find.byWidgetPredicate(
  (e) => e is BooruImage && e.imageUrl == 'https://a.test/$name.jpg',
);

const _shared = '0cc175b9c0f1b6a831c399e269772661';

void main() {
  late FakeBooruBackend backend;
  late MemoryAppFileSystem files;
  late List<String> lookups;
  late List<String> fetches;
  late List<ListedAnime> watched;
  ListProblem? problem;
  late FakeEmbeddedBrowserSession browser;
  late RecordingExternalUrlLauncher launcher;

  Future<HeadlessAppHarness> mount(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(1080, 2340)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    lookups = [];
    browser = FakeEmbeddedBrowserSession();
    launcher = RecordingExternalUrlLauncher();
    fetches = [];
    problem = null;
    watched = [
      _anime('1', 'AoT', ['Attack on Titan']),
      _anime('2', 'Monster', [], AnimeStatus.planned),
    ];
    files = MemoryAppFileSystem();
    final harness = await HeadlessAppHarness.mount(
      tester,
      createRuntime: (b) {
        backend = b;
        void page(String site, String query, int page, List<TestPost> posts) =>
            b.enqueuePostSuccess(
              siteUrl: site,
              query: query,
              page: page,
              result: testPostResult(posts),
            );
        page(FakeBooruBackend.siteUrl, '', 1, [
          _post(1, {'1girl', 'Shingeki_no_Kyojin'}),
          _post(2, {'1girl'}),
          _post(3, {'elden_ring'}),
        ]);
        page(FakeBooruBackend.siteUrl, '', 2, [
          _post(4, {'attack_on_titan'}),
          _post(5, {'monster'}),
        ]);
        page(FakeBooruBackend.siteUrl, '', 3, []);
        // Only one of the copies says what it's from.
        page(FakeBooruBackend.siteUrl, 'cat', 1, [
          _post(6, {'cat'}, md5: _shared),
          _post(7, {'cat'}),
        ]);
        page(FakeBooruBackend.siteUrlB, 'cat', 1, [
          _post(8, {'cat', 'elden_ring'}, md5: _shared),
        ]);
        b.findTags = (name) async {
          lookups.add(name);
          return [
            if (name == 'Attack on Titan')
              (
                name: 'shingeki_no_kyojin',
                alias: 'attack_on_titan',
                isSeries: true,
                postCount: 9,
              ),
            if (name == 'Elden Ring')
              (name: 'elden_ring', alias: null, isSeries: true, postCount: 5),
            if (name == 'Monster')
              (name: 'monster', alias: null, isSeries: false, postCount: 99),
          ];
        };
        return b.createRuntime(
          configs: [b.config, b.configB],
          appFilePicker: TestAppFilePicker(
            filePath: '/games.csv',
            directoryPath: '/out',
          ),
          fileSystem: files,
          externalUrlLauncher: launcher,
          embeddedBrowserFactory: FakeEmbeddedBrowserFactory(
            sessions: [browser],
          ),
        );
      },
      additionalOverrides: [
        bookmarkStatsProvider.overrideWith(
          (_) => Stream.value((
            tags: {
              StatKind.characters: [
                (tag: 'levi_ackerman', count: 7),
                (tag: 'eren_yeager', count: 2),
              ],
              StatKind.titles: [(tag: 'naruto', count: 5)],
              StatKind.artists: [(tag: 'someone', count: 3)],
            },
            done: true,
            hasMore: false,
            incomplete: false,
          )),
        ),
        listFetcherProvider.overrideWithValue((service, user, {key}) async {
          fetches.add('${service.name} $user $key');
          if (problem case final problem?) throw ListServiceException(problem);
          return watched;
        }),
      ],
    );
    await harness.waitForListing(postId: 1);
    return harness;
  }

  final button = find.byType(MyListsButton);
  final toggle = find.descendant(
    of: button,
    matching: find.byType(IconButton),
  );

  /// The label has to be on the button, whatever shape the theme gives it.
  void expectTextInside(WidgetTester tester) {
    final button = find.byType(FloatingActionButton);
    final material = find.descendant(
      of: button,
      matching: find.byType(Material),
    );
    final label = find.descendant(of: button, matching: find.byType(Text));
    final outline = tester
        .widget<Material>(material.first)
        .shape!
        .getOuterPath(tester.getRect(material.first));
    final text = tester.getRect(label);
    expect(outline.contains(text.centerLeft), isTrue);
    expect(outline.contains(text.centerRight), isTrue);
  }

  Future<void> addList(
    HeadlessAppHarness harness,
    String name,
    List<String> titles,
  ) async {
    final notifier = harness.read(myListsProvider.notifier);
    final list = await notifier.create(name);
    await harness
        .read(myListsFilterProvider.notifier)
        .select(list.id, selected: true);
    await notifier.addTitles(list.id, titles);
    harness.read(titleMatcherProvider.notifier).start().ignore();
    await harness.pumpUntil(
      () => harness.read(myListsProvider).pending.isEmpty,
    );
    await harness.settle();
  }

  testWidgets('makes a list and finds the tags of its titles', (tester) async {
    final harness = await mount(tester);
    final t = appStrings(tester).my_lists;
    expect(toggle, findsNothing);

    GoRouter.of(tester.element(postGrid().first)).push('/my_lists').ignore();
    await harness.pumpUntilFound(find.text(t.new_list));
    await harness.settle();
    expectTextInside(tester);
    await tester.tap(find.text(t.new_list));
    await harness.settle();
    await tester.tap(find.text(t.empty_list));
    await harness.settle();
    await tester.enterText(find.byType(TextField).last, 'Watched');
    await harness.settle();
    await tester.tap(find.text(t.create));
    await harness.pumpUntilFound(find.byType(MyListPage));
    await harness.settle();
    expect(find.text(t.empty), findsOneWidget);
    expectTextInside(tester);

    await files.writeString('/games.csv', 'id,name\n1,Elden Ring\n2,Monster');
    await tester.tap(find.text(t.add));
    await harness.settle();
    await tester.enterText(
      find.byType(TextField).last,
      'Attack on Titan Season 3',
    );
    await tester.tap(find.text(t.choose_file));
    await harness.settle();
    await tester.tap(find.widgetWithText(FilledButton, t.add));
    await harness.pumpUntil(
      () =>
          harness.read(myListsProvider).pending.isEmpty &&
          harness.read(myListsProvider).lists.isNotEmpty,
    );
    await harness.settle();
    await tester.pump(const Duration(seconds: 5));

    List<ListTitle> titles() =>
        harness.read(myListsProvider).lists.single.titles;
    expect(titles().map((e) => e.name), [
      'Attack on Titan Season 3',
      'Elden Ring',
      'Monster',
    ]);
    expect(titles().first.tags, ['shingeki_no_kyojin', 'attack_on_titan']);
    expect(find.text(t.missing), findsOneWidget);
    expect(lookups, [
      'Attack on Titan Season 3',
      'Attack on Titan',
      'Elden Ring',
      'Monster',
    ]);

    // The user picks the tag instead.
    await tester.tap(find.text('Monster'));
    await harness.settle();
    await tester.enterText(find.byType(TextField).last, 'Monster Manga');
    await tester.pump(const Duration(seconds: 1));
    await harness.settle();
    await tester.tap(find.text(t.add_typed(tag: 'monster_manga')));
    await harness.settle();
    expect(titles().last.tags, ['monster_manga']);
    await tester.tap(find.text(t.remove));
    await harness.settle();
    expect(titles(), hasLength(2));

    // Its tag is still known when it comes back.
    final asked = lookups.length;
    final notifier = harness.read(myListsProvider.notifier);
    await notifier.addTitles(1, ['MONSTER']);
    expect(titles().last.tags, ['monster_manga']);
    expect(lookups, hasLength(asked));
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows only posts of the chosen lists', (tester) async {
    final harness = await mount(tester);
    await addList(harness, 'Anime', ['Attack on Titan']);
    await addList(harness, 'Games', ['Elden Ring']);
    final notifier = harness.read(myListsProvider.notifier);

    // Loads more to fill the screen.
    await tester.tap(toggle.first);
    await harness.pumpUntilFound(postTile(4));
    expect(postTile(1), findsOneWidget);
    expect(postTile(2), findsNothing);
    expect(postTile(3), findsOneWidget);
    expect(postTile(5), findsNothing);

    // Turned off titles and lists are left out right away.
    await notifier.setEnabled(1, {'attackontitan'}, enabled: false);
    await harness.pumpUntil(() => postTile(1).evaluate().isEmpty);
    expect(postTile(3), findsOneWidget);
    await harness
        .read(myListsFilterProvider.notifier)
        .select(2, selected: false);
    // Nothing is left to filter by.
    await harness.pumpUntilFound(postTile(2));

    // It says so instead of hiding everything.
    await tester.tap(toggle.first);
    await tester.tap(toggle.first);
    await harness.pumpUntilFound(find.byType(MyListsPage));
    await tester.pump(const Duration(seconds: 6));
    expect(tester.takeException(), isNull);
  });

  testWidgets('counts the tags of every copy in multi-search', (tester) async {
    final harness = await mount(tester);
    await addList(harness, 'Games', ['Elden Ring']);
    GoRouter.of(
      tester.element(postGrid().first),
    ).push('/multi_search?$kInitialQueryKey=cat').ignore();
    final tiles = find.byType(MultiSearchGridItem);
    await harness.pumpUntil(() => tiles.evaluate().length == 2);
    await harness.settle();

    await tester.tap(toggle.last);
    await harness.pumpUntil(() => tiles.evaluate().length == 1);
    await tester.pump(const Duration(seconds: 2));
    await tester.tap(toggle.last);
    await harness.pumpUntil(() => tiles.evaluate().length == 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('keeps titles for later when the site fails', (tester) async {
    final harness = await mount(tester);
    final find = backend.findTags;
    backend.findTags = (_) async => throw Exception('offline');
    final notifier = harness.read(myListsProvider.notifier);
    await notifier.create('Games');
    await notifier.addTitles(1, ['Elden Ring']);
    harness.read(titleMatcherProvider.notifier).start().ignore();
    await harness.pumpUntil(
      () =>
          harness.read(titleMatcherProvider).status == TitleMatchStatus.failed,
    );
    expect(harness.read(myListsProvider).pending, hasLength(1));

    backend.findTags = find;
    harness.read(titleMatcherProvider.notifier).start().ignore();
    await harness.pumpUntil(
      () => harness.read(myListsProvider).pending.isEmpty,
    );
    // Everything is saved.
    harness.container.invalidate(myListsProvider);
    expect(harness.read(myListsProvider).lists.single.titles.single.tags, [
      'elden_ring',
    ]);
  });

  testWidgets('connects a list and keeps it up to date', (tester) async {
    final harness = await mount(tester);
    final t = appStrings(tester).my_lists;
    MyList list() => harness.read(myListsProvider).lists.single;

    GoRouter.of(tester.element(postGrid().first)).push('/my_lists').ignore();
    await harness.pumpUntilFound(find.text(t.new_list));
    await harness.settle();
    await tester.tap(find.text(t.new_list));
    await harness.settle();
    await tester.tap(find.text(t.sync.from(service: 'AniList')));
    await harness.settle();
    await tester.enterText(find.byType(TextField).last, 'someone');
    await harness.settle();

    // Nothing is made while it doesn't work.
    problem = ListProblem.private;
    await tester.tap(find.text(t.sync.connect));
    await harness.settle();
    expect(find.text(t.sync.problems.private), findsOneWidget);
    expect(harness.read(myListsProvider).lists, isEmpty);

    problem = null;
    await tester.tap(find.text(t.sync.connect));
    await harness.pumpUntilFound(find.byType(MyListPage));
    await harness.pumpUntil(
      () => harness.read(myListsProvider).pending.isEmpty,
    );
    await harness.settle();
    expect(fetches, ['anilist someone null', 'anilist someone null']);
    // Found by its other name. Planned ones don't count, so nobody asks.
    expect(list().counted.single.tags, [
      'shingeki_no_kyojin',
      'attack_on_titan',
    ]);
    expect(lookups, ['AoT', 'Attack on Titan']);
    expect(find.text('AoT'), findsOneWidget);
    expect(find.text('Monster'), findsNothing);
    expect(find.text(t.sync.updated(time: t.sync.just_now)), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (e) => e is BooruRawImage && e.imageUrl == 'https://a.test/cover1.jpg',
      ),
      findsOneWidget,
    );
    // It can be seen large.
    final coverImage = find.byWidgetPredicate(
      (e) => e is BooruRawImage && e.imageUrl == 'https://a.test/cover1.jpg',
    );
    await tester.longPress(coverImage.first);
    await harness.settle();
    // It isn't from a post.
    expect(find.text(appStrings(tester).download.download), findsNothing);
    await tester.tap(find.text(t.pictures.view));
    await harness.settle();
    final large = find.descendant(
      of: find.byType(InteractiveViewer),
      matching: coverImage,
    );
    expect(large, findsOneWidget);
    expect(tester.getSize(large).width, greaterThan(250));
    await tester.tapAt(const Offset(180, 400));
    await harness.settle();
    expect(large, findsNothing);
    // One the user picked comes before it, until it's unlocked.
    await harness.read(tagPicturesProvider.notifier).choose(
      'shingeki_no_kyojin',
      (
        siteId: backend.config.id,
        url: 'https://a.test/picked.jpg',
        postId: '900',
        artists: null,
      ),
    );
    await harness.settle();
    expect(_image('picked'), findsOneWidget);
    expect(coverImage, findsNothing);
    await harness.read(lockedPicturesProvider.notifier).unlock([
      'shingeki_no_kyojin',
    ]);
    await harness.settle();
    expect(coverImage, findsOneWidget);

    await tester.tap(find.text('AoT'));
    await harness.settle();
    await tester.tap(find.text(t.open_on(service: 'AniList')));
    await harness.settle();
    expect('${launcher.launched.single.$1}', 'https://anilist.co/anime/1');
    await tester.tapAt(const Offset(10, 10));
    await harness.settle();

    // They can count too, without reading the list again.
    await tester.tap(find.byTooltip(t.sync.settings(service: 'AniList')));
    await harness.settle();
    await tester.tap(find.text(t.sync.statuses.planned));
    await harness.settle();
    await tester.tap(find.text(appStrings(tester).generic.action.save));
    await harness.settle();
    expect(list().counted, hasLength(2));
    expect(fetches, hasLength(2));
    await harness.pumpUntil(
      () => harness.read(myListsProvider).pending.isEmpty,
    );

    // The user's changes stay when the list changes.
    final notifier = harness.read(myListsProvider.notifier);
    await notifier.setTags('monster', ['monster_(manga)']);
    await notifier.setEnabled(1, {'monster'}, enabled: false);
    await notifier.addTitles(1, ['Elden Ring']);
    watched = [
      _anime('2', 'MONSTER!', [], AnimeStatus.watching),
      _anime('3', 'Attack on Titan', []),
    ];
    await tester.tap(find.byTooltip(t.sync.refresh));
    await harness.pumpUntil(() => fetches.length == 3);
    await harness.pumpUntil(
      () => harness.read(myListsProvider).pending.isEmpty,
    );
    await harness.settle();
    expect(
      {for (final e in list().titles) e.name: e.enabled},
      {'Elden Ring': true, 'Attack on Titan': true, 'MONSTER!': false},
    );
    expect(list().titles.last.tags, ['monster_(manga)']);

    // A failed update changes nothing, and says why.
    final before = list();
    problem = ListProblem.empty;
    await tester.tap(find.byTooltip(t.sync.refresh));
    await harness.pumpUntil(() => fetches.length == 4);
    await harness.settle();
    expect(
      find.text(t.sync.failed(reason: t.sync.problems.empty)),
      findsOneWidget,
    );
    expect(list(), before);
    harness.container.invalidate(myListsProvider);
    expect(list(), before);
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('updates a connected list once a day', (tester) async {
    final harness = await mount(tester);
    final notifier = harness.read(myListsProvider.notifier);
    ListSource source(DateTime? updatedAt) => ListSource(
      service: ListService.mal,
      user: 'someone',
      statuses: const {AnimeStatus.completed},
      updatedAt: updatedAt,
    );
    await harness.read(malClientIdProvider.notifier).save(' key ');

    await notifier.create(
      'Anime',
      source: source(DateTime.now().subtract(const Duration(hours: 5))),
    );
    // The button in the listing starts it.
    await harness.pumpUntilFound(toggle);
    await harness.settle();
    expect(fetches, isEmpty);

    await notifier.setSource(
      1,
      'mal:someone',
      source(DateTime.now().subtract(const Duration(hours: 25))),
    );
    harness.container.invalidate(listUpdaterProvider);
    await harness.pumpUntil(() => fetches.isNotEmpty);
    await harness.pumpUntil(
      () =>
          harness.read(myListsProvider).pending.isEmpty &&
          harness.read(myListsProvider).lists.single.titles.isNotEmpty,
    );
    expect(fetches, ['mal someone key']);

    harness.container.invalidate(listUpdaterProvider);
    await tester.pump(const Duration(seconds: 2));
    expect(fetches, hasLength(1));
  });

  testWidgets('shows titles with the same tag as one', (tester) async {
    final harness = await mount(tester);
    final t = appStrings(tester).my_lists;
    await addList(harness, 'Anime', [
      'Attack on Titan Season 2',
      'Elden Ring',
      'Attack on Titan',
    ]);
    GoRouter.of(tester.element(postGrid().first)).push('/my_lists/1').ignore();
    await harness.pumpUntilFound(find.byType(MyListPage));
    await harness.settle();
    expect(find.byType(Switch), findsNWidgets(3));

    await tester.tap(find.byWidgetPredicate((e) => e is PopupMenuButton));
    await harness.settle();
    await tester.tap(find.text(t.compact));
    await harness.settle();
    expect(find.byType(Switch), findsNWidgets(2));
    expect(find.text('Attack on Titan'), findsOneWidget);
    expect(find.text('Attack on Titan Season 2'), findsNothing);
    expect(harness.read(myListsProvider).lists.single.length, 2);

    // One switch for all of them.
    MyList list() => harness.read(myListsProvider).lists.single;
    await tester.tap(find.byType(Switch).first);
    await harness.settle();
    expect(list().titles.map((e) => e.enabled), [false, true, false]);

    // They are still there.
    await tester.tap(find.text('Attack on Titan'));
    await harness.settle();
    expect(find.text('Attack on Titan Season 2'), findsOneWidget);
    expect(find.byType(Switch), findsNWidgets(4));
    harness.container.invalidate(myListsProvider);
    expect(list().compact, isTrue);
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('merges lists, which go on updating', (tester) async {
    final harness = await mount(tester);
    final t = appStrings(tester).my_lists;
    final notifier = harness.read(myListsProvider.notifier);
    MyList list() => harness.read(myListsProvider).lists.single;
    ListSource source(ListService service) => ListSource(
      service: service,
      user: 'someone',
      statuses: const {AnimeStatus.completed},
      updatedAt: DateTime.now(),
    );
    await notifier.create('A', source: source(ListService.anilist));
    await notifier.takeOver(1, 'anilist:someone', [
      _anime('1', 'Attack on Titan', ['Shingeki no Kyojin']),
      _anime('2', 'Monster', [], AnimeStatus.planned),
    ]);
    await notifier.create('B', source: source(ListService.mal));
    await notifier.takeOver(2, 'mal:someone', [
      _anime('1', 'Shingeki no Kyojin', []),
      _anime('2', 'Monster', []),
      _anime('3', 'Frieren', []),
    ]);
    await notifier.addTitles(2, ['Elden Ring']);
    await notifier.setEnabled(1, {'attackontitan'}, enabled: false);
    await harness
        .read(myListsFilterProvider.notifier)
        .select(2, selected: true);

    GoRouter.of(tester.element(postGrid().first)).push('/my_lists/1').ignore();
    await harness.pumpUntilFound(find.byType(MyListPage));
    await harness.settle();
    await tester.tap(find.byWidgetPredicate((e) => e is PopupMenuButton));
    await harness.settle();
    await tester.tap(find.text(t.merge_with));
    await harness.settle();
    await tester.tap(find.textContaining('B · '));
    await harness.settle();
    await tester.enterText(find.byType(TextField).last, 'Everything');
    await harness.settle();
    await tester.tap(find.text(t.merge));
    await harness.settle();

    expect(list().name, 'Everything');
    expect(harness.read(myListsFilterProvider).selected, {1});
    // Titles of both are there once, unless they only count on one.
    const names = ['Elden Ring', 'Attack on Titan', 'Monster', 'Frieren'];
    expect(list().counted.map((e) => e.name), names);
    expect(find.byTooltip(t.sync.refresh), findsNWidgets(2));

    // Updating one leaves the other alone, and doesn't turn anything on.
    watched = [
      _anime('1', 'Attack on Titan', ['Shingeki no Kyojin']),
      _anime('9', 'Okami', []),
    ];
    await tester.tap(find.byTooltip(t.sync.refresh).first);
    await harness.pumpUntil(() => list().titles.any((e) => e.name == 'Okami'));
    expect(fetches, ['anilist someone null']);
    expect(list().counted.map((e) => e.name), [
      'Elden Ring',
      'Attack on Titan',
      'Okami',
      'Monster',
      'Frieren',
    ]);
    expect(list().counted[1].enabled, isFalse);
    final before = list();
    harness.container.invalidate(myListsProvider);
    expect(list(), before);
    await harness.pumpUntil(
      () => harness.read(myListsProvider).pending.isEmpty,
    );
    await tester.pump(const Duration(seconds: 6));
    expect(tester.takeException(), isNull);
  });

  testWidgets('reads lists saved before they could be merged', (tester) async {
    final harness = await mount(tester);
    await harness
        .read(miscDataStoreProvider)
        .put(
          kMyListsKey,
          '{"lists":[{"id":1,"name":"Anime","source":{"service":"anilist",'
          '"user":"Someone","statuses":["completed"],'
          '"updatedAt":"2026-12-28T20:00:00.000"},"titles":['
          '{"name":"Mine","tags":["mine"]},{"name":"Lost OVA","tags":[]},'
          '{"name":"AoT","tags":["aot"],"id":"1","status":"completed"},'
          '{"name":"Monster","id":"2","status":"planned"}]}],"known":{}}',
        );
    harness.container.invalidate(myListsProvider);

    final list = harness.read(myListsProvider).lists.single;
    expect(list.sources.single.key, 'anilist:someone');
    // More titles can be matched now, so it's looked for again.
    expect(list.titles[1].isPending, isTrue);
    expect(list.titles.map((e) => e.source), [
      null,
      null,
      'anilist:someone',
      'anilist:someone',
    ]);
    expect(list.counted.map((e) => e.name), ['Mine', 'Lost OVA', 'AoT']);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('adds the games of a page on Backloggd', (tester) async {
    final harness = await mount(tester);
    final t = appStrings(tester).my_lists;
    void show(String url, List<String> games) {
      browser
        ..current = Uri.parse(url)
        ..javascriptResults[kBackloggdGamesScript] = jsonEncode(
          jsonEncode(games),
        );
    }

    GoRouter.of(tester.element(postGrid().first)).push('/my_lists').ignore();
    await harness.pumpUntilFound(find.text(t.new_list));
    await harness.settle();
    await tester.tap(find.text(t.new_list));
    await harness.settle();
    await tester.tap(find.text(t.backloggd.from));
    await harness.settle();
    await tester.enterText(find.byType(TextField).last, 'some one');
    await harness.settle();
    await tester.tap(find.text(t.backloggd.open));
    await harness.pumpUntilFound(find.byType(BackloggdPage));
    await harness.pumpUntil(() => browser.loadedUris.isNotEmpty);
    expect(
      '${browser.loadedUris.single}',
      'https://backloggd.com/u/some%20one/games/',
    );
    await harness.pumpUntilFound(find.text(t.backloggd.no_games));

    // Changes without a new load are noticed too.
    show('https://backloggd.com/u/a/games/', ['Elden Ring', 'elden ring']);
    await harness.pumpUntilFound(find.text(t.backloggd.add(n: 1)));
    expect(harness.read(myListsProvider).lists.single.titles, isEmpty);
    await tester.tap(find.text(t.backloggd.add(n: 1)));
    await harness.pumpUntilFound(find.text(t.backloggd.all_added));

    show('https://www.backloggd.com/u/a/games?page=2', [
      'Elden Ring',
      'Monster',
    ]);
    await harness.pumpUntilFound(find.text(t.backloggd.add(n: 1)));
    await tester.tap(find.text(t.backloggd.add(n: 1)));
    await harness.pumpUntilFound(find.text(t.backloggd.all_added));

    // Other sites aren't read.
    show('https://example.com/games/', ['Okami']);
    await harness.pumpUntilFound(find.text(t.backloggd.no_games));

    await harness.pumpUntil(
      () => harness.read(myListsProvider).pending.isEmpty,
    );
    final list = harness.read(myListsProvider).lists.single;
    expect(list.name, 'Backloggd');
    expect(
      {for (final e in list.titles) e.name: e.tags},
      {
        'Elden Ring': ['elden_ring'],
        'Monster': <String>[],
      },
    );
    expect(harness.read(backloggdUserProvider), 'some one');

    Navigator.of(tester.element(find.byType(BackloggdPage))).pop();
    await harness.settle();
    expect(find.byType(MyListPage), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    expect(tester.takeException(), isNull);
  });

  testWidgets('exports the tags of a list to leave them out', (tester) async {
    const channel = MethodChannel('flutter.baseflow.com/permissions/methods');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'checkPermissionStatus' ? 1 : null,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final harness = await mount(tester);
    final t = appStrings(tester).my_lists;
    await addList(harness, 'My: anime/games!', [
      'Elden Ring',
      'Attack on Titan',
      'Attack on Titan Season 2',
      'Monster',
      'Okami',
    ]);
    final notifier = harness.read(myListsProvider.notifier);
    await notifier.setTags('okami', ['okami']);
    await notifier.setEnabled(1, {'okami'}, enabled: false);
    await files.createDirectory('/out');

    GoRouter.of(tester.element(postGrid().first)).push('/my_lists/1').ignore();
    await harness.pumpUntilFound(find.byType(MyListPage));
    await harness.settle();
    await tester.tap(find.byTooltip(t.export_tags));
    await harness.settle();

    // Each once, without those that are off or have no tag.
    final file = (await files.listDirectory('/out')).single.path;
    expect(file, matches(r'^/out/My_anime_games_tags_[\d.]+\.txt$'));
    expect(
      await files.readString(file),
      '-elden_ring -shingeki_no_kyojin -attack_on_titan',
    );
    expect(find.textContaining('My_anime_games_tags_'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('imports tags as a new list, and into one', (tester) async {
    final harness = await mount(tester);
    final t = appStrings(tester).my_lists;
    GoRouter.of(tester.element(postGrid().first)).push('/my_lists').ignore();
    await harness.pumpUntilFound(find.byTooltip(t.import_list));
    await harness.settle();

    // Titles aren't tags.
    await files.writeString('/games.csv', 'Attack on Titan\nElden Ring');
    await tester.tap(find.byTooltip(t.import_list));
    await harness.settle();
    expect(find.text(t.no_tags), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));

    await files.writeString(
      '/games.csv',
      '-Elden_Ring -monster_(manga) -kiss_x_sis -kissxsis '
          '-ani_(xai) -ani_(studio) -elden_ring',
    );
    await tester.tap(find.byTooltip(t.import_list));
    await harness.settle();
    expect(find.text(t.import_description(n: 6)), findsOneWidget);
    await tester.tap(find.text(t.create));
    await harness.pumpUntilFound(find.byType(MyListPage));
    await harness.settle();
    MyList list() => harness.read(myListsProvider).lists.single;
    Map<String, List<String>?> tags() => {
      for (final title in list().titles) title.name: title.tags,
    };
    expect(list().name, 'games');
    expect(tags(), {
      'elden ring': ['elden_ring'],
      'monster (manga)': ['monster_(manga)'],
      'kiss x sis': ['kiss_x_sis', 'kissxsis'],
      'ani (xai)': ['ani_(xai)'],
      'ani studio': ['ani_(studio)'],
    });
    // The tags are known, so nobody asks.
    expect(lookups, isEmpty);
    expect(harness.read(myListsFilterProvider).selected, {1});

    await files.writeString('/games.csv', 'elden_ring\nnaruto\nkiss_x_sis!');
    await tester.tap(find.byTooltip(t.import_tags));
    await harness.settle();
    expect(find.text(t.imported(n: 2)), findsOneWidget);
    expect(tags()['naruto'], ['naruto']);
    expect(tags()['kiss x sis'], ['kiss_x_sis', 'kissxsis', 'kiss_x_sis!']);
    expect(tags()['elden ring'], ['elden_ring']);
    await tester.pump(const Duration(seconds: 6));
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows the characters of a title, and keeps favorites', (
    tester,
  ) async {
    final harness = await mount(tester);
    final t = appStrings(tester).my_lists;
    await addList(harness, 'Anime', ['Attack on Titan']);
    final asked = <String>[];
    var offline = true;
    backend.findCharacters = (tag) async {
      asked.add(tag);
      if (offline) throw Exception('offline');
      return [
        for (final name in ['mikasa_ackerman', 'levi_(shingeki_no_kyojin)'])
          (name: name, alias: null, isSeries: false, postCount: 1200),
      ];
    };
    const filters = 'rating:general order:score';
    backend.enqueuePosts(
      query: 'levi_(shingeki_no_kyojin) $filters',
      page: 1,
      posts: [_picture(501, 'levi')],
    );
    List<String> pictures() => [
      for (final query in backend.postQueries)
        if (query.endsWith(' $filters')) query.split(' ').first,
    ];
    GoRouter.of(tester.element(postGrid().first)).push('/my_lists/1').ignore();
    await harness.pumpUntilFound(find.byType(MyListPage));
    await harness.settle();
    await tester.tap(find.text('Attack on Titan'));
    await harness.settle();
    await tester.tap(find.byTooltip(t.favorites.add));
    await harness.settle();
    await tester.tap(find.text(t.characters.title));
    await harness.pumpUntilFound(find.text(t.characters.failed));
    await harness.settle();
    offline = false;
    await tester.tap(find.text(appStrings(tester).generic.action.retry));
    await harness.pumpUntilFound(find.text('mikasa ackerman'));
    await harness.settle();
    expect(asked, ['shingeki_no_kyojin', 'shingeki_no_kyojin']);
    expect(find.text(t.characters.posts(n: '1.2K')), findsNWidgets(2));

    // The title has no cover, so it got one of these too.
    await harness.pumpUntil(() => pictures().length == 3);
    expect(pictures().first, 'shingeki_no_kyojin');
    await harness.settle();
    final picture = find.byWidgetPredicate(
      (e) => e is BooruImage && e.imageUrl == 'https://a.test/levi.jpg',
    );
    expect(picture, findsOneWidget);

    // As large pictures, and that stays.
    await tester.tap(find.byTooltip(t.view_thumbnails));
    await harness.settle();
    expect(find.byType(PictureTile), findsNWidgets(2));
    expect(picture, findsOneWidget);
    expect(pictures(), hasLength(3));
    harness.container.invalidate(thumbnailViewProvider);
    expect(harness.read(thumbnailViewProvider), isTrue);
    await tester.tap(find.byTooltip(t.view_list));
    await harness.settle();
    expect(find.byType(PictureTile), findsNothing);

    await tester.enterText(find.byType(TextField).last, 'levi');
    await harness.settle();
    expect(find.text('mikasa ackerman'), findsNothing);
    await tester.tap(find.byTooltip(t.favorites.add));
    await harness.settle();

    // Both are on the first page, and stay without the list.
    final navigator = Navigator.of(
      tester.element(find.byType(TitleCharactersPage)),
    );
    navigator
      ..pop()
      ..pop();
    await harness.settle();
    await harness.read(myListsProvider.notifier).delete(1);
    GoRouter.of(tester.element(postGrid().first)).push('/my_lists').ignore();
    await harness.pumpUntilFound(find.text(t.favorites.titles));
    await harness.settle();
    expect(find.widgetWithText(InputChip, 'Attack on Titan'), findsOneWidget);
    const levi = 'levi (shingeki no kyojin)';
    final chip = find.widgetWithText(InputChip, levi);
    expect(chip, findsOneWidget);
    // The picture is there again, without asking for it.
    harness.container
      ..invalidate(listFavoritesProvider)
      ..invalidate(tagPicturesProvider);
    await harness.settle();
    expect(chip, findsOneWidget);
    expect(picture, findsOneWidget);
    expect(pictures().toSet(), hasLength(pictures().length));

    await harness.read(thumbnailViewProvider.notifier).set(enabled: true);
    await harness.settle();
    expect(find.byType(PictureTile), findsNWidgets(2));
    await harness.read(thumbnailViewProvider.notifier).set(enabled: false);
    await harness.settle();

    // Removing can be undone.
    tester.widget<InputChip>(chip).onDeleted!();
    await harness.settle();
    expect(chip, findsNothing);
    await tester.tap(find.text(t.favorites.undo));
    await harness.settle();
    expect(chip, findsOneWidget);
    await tester.pump(const Duration(seconds: 6));

    await tester.tap(chip);
    await harness.pumpUntilFound(find.byType(MultiSearchPage));
    expect(
      tester.widget<MultiSearchPage>(find.byType(MultiSearchPage)).initialQuery,
      'levi_(shingeki_no_kyojin)',
    );
    await tester.pump(const Duration(seconds: 6));
    expect(tester.takeException(), isNull);
  });

  testWidgets('looks again for titles that got a song', (tester) async {
    final harness = await mount(tester);
    watched = [
      _anime('1', 'Blur', []),
      _anime('2', 'Answer', [], AnimeStatus.completed, true),
      _anime('3', 'Elden Ring', []),
    ];
    final now = DateTime.now().toIso8601String();
    String title(String name, String tag, [String id = '']) =>
        '{"name":"$name","tags":["$tag"]'
        '${id.isEmpty ? '' : ',"id":"$id","source":"anilist:a","status":"completed"'}}';
    await harness
        .read(miscDataStoreProvider)
        .put(
          kMyListsKey,
          '{"matching":2,"lists":[{"id":1,"name":"Anime","sources":[{'
          '"service":"anilist","user":"a","statuses":["completed"],'
          '"updatedAt":"$now"}],"titles":[${[
            title('Mafia', 'mafia_(vocaloid)'),
            title('taidada (zutomayo)', 'taidada_(zutomayo)'),
            title('Blur', 'blur_(band)', '1'),
            title('Answer', 'answer_(vocaloid)', '2'),
            title('Elden Ring', 'my_own_tag', '3'),
          ].join(',')}]}],"known":{"blur":["blur_(band)"],"ico":["ico"]}}',
        );
    harness.container.invalidate(myListsProvider);
    MyLists lists() => harness.read(myListsProvider);
    Map<String, List<String>?> tags() => {
      for (final title in lists().lists.single.titles) title.name: title.tags,
    };
    expect(lists().known, {
      'ico': ['ico'],
    });
    expect(tags()['Mafia'], isNull);
    expect(tags()['taidada (zutomayo)'], ['taidada_(zutomayo)']);
    // It isn't known yet whether these are music.
    expect(tags()['Blur'], ['blur_(band)']);

    // Updated right away for that, though it's not a day old.
    await harness.pumpUntilFound(toggle);
    await harness.pumpUntil(() => fetches.isNotEmpty);
    await harness.pumpUntil(() => lists().pending.isEmpty);
    await harness.settle();
    expect(tags(), {
      'Mafia': <String>[],
      'taidada (zutomayo)': ['taidada_(zutomayo)'],
      'Answer': ['answer_(vocaloid)'],
      'Blur': <String>[],
      'Elden Ring': ['my_own_tag'],
    });

    // Only once.
    harness.container.invalidate(listUpdaterProvider);
    await tester.pump(const Duration(seconds: 2));
    expect(fetches, hasLength(1));
  });

  testWidgets('pictures come from the site the user chose', (tester) async {
    final harness = await mount(tester);
    final t = appStrings(tester).my_lists;
    await harness
        .read(listFavoritesProvider.notifier)
        .set(
          FavoriteKind.characters,
          ListFavorite.character('levi'),
          isFavorite: true,
        );
    await harness
        .read(listFavoritesProvider.notifier)
        .set(
          FavoriteKind.characters,
          ListFavorite.character('eren'),
          isFavorite: true,
        );
    // This account can't use that many tags at once.
    backend
      ..enqueuePostFailure(
        siteUrl: FakeBooruBackend.siteUrl,
        query: 'levi rating:general order:score',
        page: 1,
        error: ServerError(httpStatusCode: 422, message: ''),
      )
      ..enqueuePostFailure(
        siteUrl: FakeBooruBackend.siteUrl,
        query: 'eren rating:general order:score',
        page: 1,
        error: ServerError(httpStatusCode: 422, message: ''),
      )
      ..enqueuePosts(
        query: 'levi rating:general',
        page: 1,
        posts: [_picture(501, 'levi')],
      )
      ..enqueuePosts(
        query: 'eren rating:general',
        page: 1,
        posts: [_picture(502, 'eren')],
      );
    GoRouter.of(tester.element(postGrid().first)).push('/my_lists').ignore();
    await harness.pumpUntilFound(_image('levi'));
    await harness.pumpUntilFound(_image('eren'));
    expect(backend.postRequests.last.limit, 20);

    // The other site has one of them.
    const filters = 'rating:g,s order:random';
    backend
      ..enqueuePosts(
        siteUrl: FakeBooruBackend.siteUrlB,
        query: 'levi $filters',
        page: 1,
        posts: [_picture(601, 'levi_b')],
      )
      ..enqueuePosts(
        siteUrl: FakeBooruBackend.siteUrlB,
        query: 'eren $filters',
        page: 1,
        posts: const [],
      )
      ..enqueuePosts(
        query: 'eren $filters',
        page: 1,
        posts: [_picture(503, 'eren_2')],
      );
    await tester.tap(find.byTooltip(t.pictures.title));
    await harness.settle();
    final sheet = find.byType(PictureSettingsSheet);
    Future<void> choose(Finder finder) async {
      final item = find.descendant(of: sheet, matching: finder);
      await tester.ensureVisible(item);
      await harness.settle();
      await tester.tap(item);
      await harness.settle();
    }

    await choose(find.text('Headless Booru B'));
    await choose(find.text(t.pictures.sorts.score));
    await tester.tap(find.text(t.pictures.sorts.random).last);
    await harness.settle();
    await choose(find.text('20'));
    await tester.tap(find.text('100').last);
    await harness.settle();
    await choose(find.text(t.pictures.ratings.sensitive));
    expect(harness.read(pictureSettingsProvider), const PictureSettings());
    await tester.tap(find.text(appStrings(tester).generic.action.save));
    await harness.settle();
    const settings = PictureSettings(
      siteId: 2,
      sort: PictureSort.random,
      limit: 100,
      ratings: {Rating.general, Rating.sensitive},
    );
    expect(harness.read(pictureSettingsProvider), settings);
    await harness.pumpUntilFound(_image('levi_b'));
    await harness.pumpUntilFound(_image('eren_2'));
    expect(backend.postRequests.last.limit, 100);
    expect(_image('levi'), findsNothing);

    // Both are still there after a restart.
    final asked = backend.postRequests.length;
    harness.container
      ..invalidate(pictureSettingsProvider)
      ..invalidate(tagPicturesProvider);
    await harness.settle();
    await tester.pump(const Duration(seconds: 1));
    expect(harness.read(pictureSettingsProvider), settings);
    expect(_image('levi_b'), findsOneWidget);
    expect(_image('eren_2'), findsOneWidget);
    expect(backend.postRequests, hasLength(asked));

    // Random finds another one when asked to.
    backend.enqueuePosts(
      query: 'eren $filters',
      page: 1,
      posts: [_picture(503, 'eren_2')],
    );
    backend.enqueuePosts(
      siteUrl: FakeBooruBackend.siteUrlB,
      query: 'levi $filters',
      page: 1,
      posts: [_picture(602, 'levi_c')],
    );
    await tester.tap(find.byTooltip(t.pictures.title));
    await harness.settle();
    await tester.tap(find.text(t.pictures.reload));
    await harness.pumpUntilFound(_image('levi_c'));
    await harness.pumpUntilFound(_image('eren_2'));

    // Long-pressing one opens its post, on the site it is from.
    backend.postsB.add(_picture(602, 'levi_c'));
    Future<void> pick(String image, String item) async {
      await tester.longPress(_image(image), warnIfMissed: false);
      await harness.pumpUntilFound(find.text(item));
      await harness.settle();
      await tester.tap(find.text(item));
      await harness.settle();
    }

    await pick('levi_c', t.pictures.view);
    final viewer = find.byType(MultiSearchDetailsPage);
    await harness.pumpUntilFound(viewer);
    await harness.settle();
    final opened = tester.widget<MultiSearchDetailsPage>(viewer).feed.posts;
    expect(opened.single.primary.post.id, 602);
    expect(opened.single.primary.site.id, 2);
    Navigator.of(tester.element(viewer)).pop();
    await harness.settle();
    // That one is gone.
    await pick('eren_2', t.pictures.view);
    await harness.pumpUntilFound(find.text(t.pictures.open_failed));
    expect(viewer, findsNothing);
    await tester.pump(const Duration(seconds: 6));
    await harness.settle();

    // Hiding the post of a picture gets another one, and not the hidden one.
    backend.enqueuePosts(
      siteUrl: FakeBooruBackend.siteUrlB,
      query: 'levi $filters',
      page: 1,
      posts: [_picture(602, 'levi_c'), _picture(606, 'levi_f')],
    );
    await pick('levi_c', appStrings(tester).post.action.hide);
    expect(
      harness.read(
        hiddenPostsProvider(backend.configB.auth.hiddenPostsSite),
      ),
      contains(602),
    );
    await harness.pumpUntilFound(_image('levi_f'));
    expect(_image('levi_c'), findsNothing);
    expect(_image('eren_2'), findsOneWidget);

    // The post of a picture can be bookmarked.
    backend.postsB.add(_picture(606, 'levi_f'));
    final post = appStrings(tester).post.detail;
    await pick('levi_f', post.add_to_bookmark);
    await tester.longPress(_image('levi_f'), warnIfMissed: false);
    await harness.pumpUntilFound(find.text(post.remove_from_bookmark));
    // Has nothing to tap.
    await tester.tap(
      find.descendant(of: find.byType(AppBar), matching: find.text(t.title)),
      warnIfMissed: false,
    );
    await harness.settle();

    // One that is turned down isn't used for that character again.
    void enqueueBoth() => backend.enqueuePosts(
      siteUrl: FakeBooruBackend.siteUrlB,
      query: 'levi $filters',
      page: 1,
      posts: [_picture(606, 'levi_f'), _picture(607, 'levi_g')],
    );
    enqueueBoth();
    await pick('levi_f', t.pictures.reject_character);
    await harness.pumpUntilFound(_image('levi_g'));
    final rejected = harness.read(rejectedPicturesProvider);
    expect(rejected.keys, ['levi']);
    expect(rejected['levi']!.single, endsWith('/606'));
    await tester.tap(find.text(appStrings(tester).favorite_tags.undo));
    await harness.pumpUntilFound(_image('levi_f'));
    expect(harness.read(rejectedPicturesProvider), isEmpty);
    enqueueBoth();
    await pick('levi_f', t.pictures.reject_character);
    await harness.pumpUntilFound(_image('levi_g'));
    await tester.pump(const Duration(seconds: 6));
    await harness.settle();

    // The posts it was chosen from.
    await pick('levi_g', t.pictures.search);
    final search = find.byType(MultiSearchPage);
    await harness.pumpUntilFound(search);
    expect(
      tester.widget<MultiSearchPage>(search).initialQuery,
      'levi $filters',
    );
    Navigator.of(tester.element(search)).pop();
    await harness.settle();

    // All of them can be allowed again.
    await tester.tap(find.byTooltip(t.pictures.title));
    await harness.settle();
    await tester.tap(find.text(t.pictures.allow_rejected(n: 1)));
    await harness.settle();
    expect(harness.read(rejectedPicturesProvider), isEmpty);
    await tester.tapAt(const Offset(180, 10));
    await harness.settle();

    // Neither are those of a hidden artist, even if only the tags tell.
    backend
      ..enqueuePosts(
        siteUrl: FakeBooruBackend.siteUrlB,
        query: 'levi $filters',
        page: 1,
        posts: [
          TestPost(
            id: 609,
            tags: const {'solo', 'some_artist'},
            thumbnailImageUrl: 'https://a.test/levi_i.jpg',
          ),
          _picture(610, 'levi_j'),
        ],
      )
      ..enqueuePosts(
        query: 'eren $filters',
        page: 1,
        posts: [_picture(503, 'eren_2')],
      );
    await harness.read(hiddenArtistNamesProvider.notifier).hide({
      'some_artist',
    });
    await harness.pumpUntilFound(_image('levi_j'));
    await harness.pumpUntilFound(_image('eren_2'));

    // The user can pick one of them, which is kept.
    backend
      ..enqueuePosts(
        siteUrl: FakeBooruBackend.siteUrlB,
        query: 'levi $filters',
        page: 1,
        posts: [_picture(611, 'levi_k'), _picture(612, 'levi_l')],
      )
      ..enqueuePosts(
        siteUrl: FakeBooruBackend.siteUrlB,
        query: 'levi $filters',
        page: 2,
        posts: [_picture(612, 'levi_l'), _picture(613, 'levi_m')],
      );
    await pick('levi_j', t.pictures.choose);
    final picker = find.byType(PicturePicker);
    await harness.pumpUntilFound(_image('levi_l'));
    expect(
      find.descendant(of: picker, matching: find.byType(BooruImage)),
      findsNWidgets(2),
    );
    await tester.tap(find.text(t.pictures.choose_more));
    await harness.pumpUntilFound(_image('levi_m'));
    expect(
      find.descendant(of: picker, matching: find.byType(BooruImage)),
      findsNWidgets(3),
    );
    await tester.tapAt(tester.getCenter(_image('levi_l')));
    await harness.settle();
    expect(picker, findsNothing);
    expect(_image('levi_l'), findsOneWidget);
    expect(harness.read(lockedPicturesProvider)['levi']!.postId, '612');

    // One character can have a query of its own.
    backend.enqueuePosts(
      siteUrl: FakeBooruBackend.siteUrlB,
      query: 'levi cape',
      page: 1,
      posts: [_picture(614, 'levi_n')],
    );
    await pick('levi_l', t.pictures.tag_query);
    final field = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    expect(tester.widget<TextField>(field).controller!.text, '{tag} $filters');
    await tester.enterText(field, '{tag} cape');
    await harness.settle();
    await tester.tap(find.text(appStrings(tester).generic.action.save));
    await harness.pumpUntilFound(_image('levi_n'));
    expect(harness.read(lockedPicturesProvider), isEmpty);
    expect(harness.read(tagQueriesProvider), {'levi': '{tag} cape'});
    expect(_image('eren_2'), findsOneWidget);
    backend.enqueuePosts(
      siteUrl: FakeBooruBackend.siteUrlB,
      query: 'levi $filters',
      page: 1,
      posts: [_picture(615, 'levi_o')],
    );
    await pick('levi_n', t.pictures.tag_query);
    await tester.tap(find.text(t.pictures.tag_query_reset));
    await harness.pumpUntilFound(_image('levi_o'));
    expect(harness.read(tagQueriesProvider), isEmpty);

    // A locked one stays when others are looked for.
    await pick('eren_2', t.pictures.lock);
    backend
      ..enqueuePosts(
        siteUrl: FakeBooruBackend.siteUrlB,
        query: 'levi $filters',
        page: 1,
        posts: [_picture(608, 'levi_h')],
      )
      ..enqueuePosts(
        query: 'eren $filters',
        page: 1,
        posts: [_picture(505, 'eren_4')],
      );
    await tester.tap(find.byTooltip(t.pictures.title));
    await harness.settle();
    await tester.tap(find.text(t.pictures.reload));
    await harness.pumpUntilFound(_image('levi_h'));
    expect(_image('eren_2'), findsOneWidget);
    // Also with other settings, and after a restart.
    final pictureSettings = harness.read(pictureSettingsProvider.notifier);
    await pictureSettings.save(const PictureSettings(limit: 50));
    await harness.settle();
    harness.container
      ..invalidate(lockedPicturesProvider)
      ..invalidate(tagPicturesProvider);
    await harness.settle();
    expect(_image('eren_2'), findsOneWidget);
    await pick('eren_2', t.pictures.unlock);
    expect(harness.read(lockedPicturesProvider), isEmpty);
    expect(_image('eren_2'), findsOneWidget);
    // Turning down a locked one unlocks it, and undoing that locks it again.
    await pick('eren_2', t.pictures.lock);
    await pick('eren_2', t.pictures.reject_character);
    expect(harness.read(lockedPicturesProvider), isEmpty);
    expect(_image('eren_2'), findsNothing);
    await tester.tap(find.text(appStrings(tester).favorite_tags.undo));
    await harness.pumpUntilFound(_image('eren_2'));
    expect(harness.read(lockedPicturesProvider).keys, ['eren']);
    await harness.read(lockedPicturesProvider.notifier).unlock(['eren']);
    await pictureSettings.save(settings);
    await tester.pump(const Duration(seconds: 6));
    await harness.settle();

    // A query of the user's own, written for another kind of site. The best
    // match is the first one, and posts without a picture don't count.
    backend
      ..enqueuePosts(
        siteUrl: FakeBooruBackend.siteUrlB,
        query: 'levi tea order:score',
        page: 1,
        posts: [
          TestPost(id: 603),
          _picture(602, 'levi_c'),
          TestPost(id: 604, thumbnailImageUrl: 'https://a.test/levi_d.jpg'),
          _picture(605, 'levi_e'),
        ],
      )
      ..enqueuePostFailure(
        siteUrl: FakeBooruBackend.siteUrlB,
        query: 'eren tea order:score',
        page: 1,
        error: ServerError(httpStatusCode: 422, message: ''),
      )
      ..enqueuePosts(
        query: 'eren tea order:score',
        page: 1,
        posts: [_picture(504, 'eren_3')],
      );
    await tester.tap(find.byTooltip(t.pictures.title));
    await harness.settle();
    await choose(find.text(t.pictures.use_query));
    expect(find.text(t.pictures.sort), findsNothing);
    await tester.enterText(
      find.descendant(of: sheet, matching: find.byType(TextField)),
      '{tag} tea sort:score',
    );
    await harness.settle();
    expect(find.textContaining('hatsune_miku tea sort:score'), findsOneWidget);
    await tester.tap(find.text(appStrings(tester).generic.action.save));
    await harness.pumpUntilFound(_image('levi_d'));
    await harness.pumpUntilFound(_image('eren_3'));
    expect(harness.read(pictureSettingsProvider).query, '{tag} tea sort:score');
    await tester.pump(const Duration(seconds: 6));
    expect(tester.takeException(), isNull);
  });

  testWidgets('titles and characters are found in every list', (tester) async {
    final asked = <String>[];
    final harness = await mount(tester);
    backend.findTags = (_) async => const [];
    backend.searchCharacters = (name) async {
      asked.add(name);
      return [
        for (final tag in ['mikasa_ackerman', 'mika_(blue_archive)'])
          (name: tag, alias: null, isSeries: false, postCount: 1200),
      ];
    };
    final t = appStrings(tester).my_lists;
    final notifier = harness.read(myListsProvider.notifier);
    for (final name in ['First', 'Second']) {
      final list = await notifier.create(name);
      await notifier.importTags(list.id, ['mikagura_school_suite', 'naruto']);
    }
    await harness
        .read(listFavoritesProvider.notifier)
        .set(
          FavoriteKind.characters,
          ListFavorite.character('mikasa_ackerman'),
          isFavorite: true,
        );
    GoRouter.of(tester.element(postGrid().first)).push('/my_lists').ignore();
    await harness.pumpUntilFound(find.byTooltip(t.find_all.title));
    await harness.settle();
    await tester.tap(find.byTooltip(t.find_all.title));
    await harness.pumpUntilFound(find.text(t.find_all.hint));
    await harness.settle();

    await tester.enterText(find.byType(TextField), 'mi');
    await tester.pump();
    // Once, with the lists it's in.
    expect(find.text('First · Second'), findsOneWidget);
    expect(find.text('mikasa ackerman'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(asked, isEmpty);

    await tester.enterText(find.byType(TextField), 'mik');
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'mika');
    await harness.pumpUntilFound(find.text('mika (blue archive)'));
    expect(asked, ['mika']);
    // The favorite isn't there twice.
    expect(find.text('mikasa ackerman'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'naru');
    await harness.settle();
    expect(find.text('First · Second'), findsOneWidget);
    await tester.tap(find.text('First · Second'));
    await harness.pumpUntilFound(find.text(t.search));
    await tester.pump(const Duration(seconds: 6));
    expect(tester.takeException(), isNull);
  });

  testWidgets('favorites have a wall, and come from the most bookmarked', (
    tester,
  ) async {
    final harness = await mount(tester);
    final t = appStrings(tester).my_lists;
    GoRouter.of(tester.element(postGrid().first)).push('/my_lists').ignore();
    await harness.pumpUntilFound(find.text(t.stats.title));
    await harness.settle();
    await tester.ensureVisible(find.text(t.stats.title));
    await harness.settle();
    await tester.tap(find.text(t.stats.title));
    final stats = find.byType(BookmarkStatsPage);
    await harness.pumpUntilFound(find.text('levi ackerman'));
    await harness.settle();

    Finder star() => find.descendant(
      of: stats,
      matching: find.byTooltip(t.favorites.add),
    );
    expect(star(), findsNWidgets(2));
    await tester.tap(star().first);
    await harness.settle();
    expect(star(), findsOneWidget);
    await tester.tap(find.text(t.stats.titles));
    await harness.settle();
    await tester.tap(star());
    await harness.settle();
    await tester.tap(find.text(t.stats.artists));
    await harness.settle();
    await tester.tap(find.text(appStrings(tester).following.follow_short));
    await harness.settle();
    expect(harness.read(followedNamesProvider), {'someone'});
    Navigator.of(tester.element(stats)).pop();
    await harness.settle();

    // What is chosen first is what it was opened for.
    await tester.tap(find.byTooltip(t.wall.title).first);
    final wall = find.byType(PictureWallPage);
    await harness.pumpUntilFound(wall);
    await harness.settle();
    Finder picture(String name) =>
        find.descendant(of: wall, matching: find.text(name));
    expect(picture('naruto'), findsOneWidget);
    expect(picture('levi ackerman'), findsNothing);
    await tester.tap(picture(t.find_all.characters));
    await harness.settle();
    expect(picture('levi ackerman'), findsOneWidget);
    double width() => tester
        .getSize(
          find.descendant(of: wall, matching: find.byType(TagPicture)).first,
        )
        .width;
    final large = width();
    expect(large, greaterThan(150));
    await tester.tap(find.byTooltip(t.wall.size));
    await harness.settle();
    expect(width(), lessThan(large));
    await tester.tap(picture('levi ackerman'), warnIfMissed: false);
    await harness.pumpUntilFound(find.byType(MultiSearchPage));
    await tester.pump(const Duration(seconds: 6));
    expect(tester.takeException(), isNull);
  });
}
