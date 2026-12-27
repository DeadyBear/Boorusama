// Dart imports:
import 'dart:async';
import 'dart:convert';
import 'dart:io';

// Flutter imports:
import 'package:flutter/services.dart';

// Package imports:
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// Project imports:
import 'package:boorusama/core/http/client/providers.dart';
import 'package:boorusama/core/image_search/providers.dart';
import 'package:boorusama/core/image_search/widgets.dart';
import 'package:boorusama/core/multi_search/widgets.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:boorusama/core/router.dart';

import 'support/app_flow_finders.dart';
import 'support/fake_booru_backend.dart';
import 'support/headless_app_harness.dart';

// MD5 of the bytes [1, 2, 3].
const _fileMd5 = '5289df737df57326fcdd22597afb1fac';
const _similarMd5 = '92eb5ffee6ae2fec3ad71c777531578f';

final _pixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGA'
  'WjR9awAAAABJRU5ErkJggg==',
);

TestPost _post(int id, String host, String md5) => TestPost(
  id: id,
  md5: md5,
  originalImageUrl: 'https://$host/$id.jpg',
);

void main() {
  late FakeBooruBackend backend;
  late StreamController<ImageSource> shared;
  late _Web web;
  late _SauceNao sauceNao;
  late File file;
  var frames = <Uint8List>[];

  Future<HeadlessAppHarness> mount(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(1080, 2340)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    shared = StreamController();
    addTearDown(shared.close);
    sauceNao = _SauceNao();
    web = _Web();
    final directory = Directory.systemTemp.createTempSync('image_search');
    addTearDown(() => directory.deleteSync(recursive: true));
    file = File('${directory.path}/shared.jpg')..writeAsBytesSync([1, 2, 3]);

    final harness = await HeadlessAppHarness.mount(
      tester,
      createRuntime: (b) {
        backend = b
          ..imageMatches = [
            (post: _post(7, 'a.test', _similarMd5), similarity: 81),
          ];
        void find(String site, String md5, List<Post> posts) =>
            b.enqueuePostSuccess(
              siteUrl: site,
              query: 'md5:$md5',
              page: 1,
              result: testPostResult(posts),
            );
        find(FakeBooruBackend.siteUrl, _fileMd5, const []);
        // Only the site without a search by image has the exact file.
        find(FakeBooruBackend.siteUrlB, _fileMd5, [
          _post(20, 'b.test', _fileMd5),
        ]);
        find(FakeBooruBackend.siteUrlB, _similarMd5, [
          _post(21, 'b.test', _similarMd5),
        ]);
        return b.createRuntime(configs: [b.config, b.configB]);
      },
      additionalOverrides: [
        imageShrinkerProvider.overrideWithValue((_) async => _pixel),
        videoFrameReaderProvider.overrideWithValue((_) async => frames),
        sharedImagesProvider.overrideWith((_) => shared.stream),
        genericDioProvider.overrideWithValue(Dio()..httpClientAdapter = web),
        sauceNaoDioProvider.overrideWithValue(
          Dio(BaseOptions(baseUrl: 'https://saucenao.test'))
            ..httpClientAdapter = sauceNao,
        ),
      ],
    );
    await harness.waitForListing(postId: 101);
    return harness;
  }

  Future<void> waitFor(WidgetTester tester, bool Function() condition) async {
    for (var i = 0; i < 100 && !condition(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(condition(), isTrue);
  }

  final tiles = find.byType(MultiSearchGridItem);

  testWidgets('searches for an image shared from another app', (tester) async {
    final harness = await mount(tester);
    final t = appStrings(tester).image_search;

    shared.add(FileImageSource(file.path));
    await waitFor(tester, () => tiles.evaluate().length == 2);
    expect(backend.searchedImages, [_pixel]);
    // The exact file comes first.
    expect(find.text(t.exact), findsOneWidget);
    expect(find.text('81%'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text(t.exact)).dx,
      lessThan(tester.getTopLeft(find.text('81%')).dx),
    );
    expect(sauceNao.requests, 0);

    // The similar one is then found on the other site too.
    await waitFor(
      tester,
      () => backend.postQueries.contains('md5:$_similarMd5'),
    );
    await harness.settle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('searches with the frames of a shared video', (tester) async {
    frames = [_pixel, Uint8List.fromList(_pixel)];
    final harness = await mount(tester);
    final video = File('${file.parent.path}/shared.mp4')
      ..writeAsBytesSync([0, 0, 0, 24, ...'ftypisom'.codeUnits]);

    shared.add(FileImageSource(video.path, isCopy: true));
    await waitFor(tester, () => backend.searchedImages.length == 2);
    await waitFor(tester, () => tiles.evaluate().length == 1);
    expect(find.text('81%'), findsOneWidget);
    // The copy made for the app doesn't stay around.
    await waitFor(tester, () => !video.existsSync());
    await harness.settle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('still finds the same video when its frames are unreadable', (
    tester,
  ) async {
    frames = [];
    final harness = await mount(tester);
    final video = File('${file.parent.path}/shared.webm')
      ..writeAsBytesSync([0x1A, 0x45, 0xDF, 0xA3, 1]);
    backend.enqueuePostSuccess(
      siteUrl: FakeBooruBackend.siteUrlB,
      query: 'md5:${md5.convert(video.readAsBytesSync())}',
      page: 1,
      result: testPostResult([
        _post(30, 'b.test', '${md5.convert(video.readAsBytesSync())}'),
      ]),
    );

    shared.add(FileImageSource(video.path));
    await waitFor(tester, () => tiles.evaluate().length == 1);
    final t = appStrings(tester).image_search;
    expect(find.text(t.exact), findsOneWidget);
    expect(find.textContaining(t.no_frames), findsNWidgets(2));
    expect(backend.searchedImages, isEmpty);
    expect(video.existsSync(), isTrue);
    await harness.settle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('searches for the picture behind a shared link', (tester) async {
    final harness = await mount(tester);
    web.photos = ['https://pbs.twimg.com/media/a.jpg'];

    shared.add(LinkImageSource(Uri.parse('https://x.com/someone/status/12')));
    await waitFor(tester, () => tiles.evaluate().length == 2);
    expect(web.requests, [
      'https://api.fxtwitter.com/2/status/12',
      'https://pbs.twimg.com/media/a.jpg?name=orig',
    ]);
    expect(find.text(appStrings(tester).image_search.exact), findsOneWidget);
    await harness.settle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('lets the user pick when a link has several pictures', (
    tester,
  ) async {
    final harness = await mount(tester);
    final t = appStrings(tester).image_search;
    web.photos = [
      'https://pbs.twimg.com/media/a.jpg',
      'https://pbs.twimg.com/media/b.jpg',
    ];

    shared.add(
      LinkImageSource(Uri.parse('https://mobile.twitter.com/i/status/12')),
    );
    await waitFor(
      tester,
      () => find.text(t.choose_picture).evaluate().isNotEmpty,
    );
    await harness.settle();
    await tester.tap(find.text('2'));
    await waitFor(tester, () => tiles.evaluate().length == 2);
    expect(web.requests.last, 'https://pbs.twimg.com/media/b.jpg?name=orig');

    await harness.settle();
    await tester.tap(find.byTooltip(t.other_pictures));
    await harness.pumpUntilFound(find.text(t.choose_picture));
    expect(tester.takeException(), isNull);
  });

  testWidgets('reads sensitive posts another way', (tester) async {
    await mount(tester);
    web
      ..sensitive = true
      ..photos = ['https://pbs.twimg.com/media/a.jpg'];

    shared.add(LinkImageSource(Uri.parse('https://x.com/someone/status/12')));
    await waitFor(tester, () => tiles.evaluate().length == 2);
    expect(web.requests, [
      'https://api.fxtwitter.com/2/status/12',
      'https://api.vxtwitter.com/Twitter/status/12',
      'https://pbs.twimg.com/media/a.jpg?name=orig',
    ]);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('asks a site with a login when nothing else can read a post', (
    tester,
  ) async {
    await mount(tester);
    backend.linkedImages = ['https://pbs.twimg.com/media/c.jpg?name=orig'];

    shared.add(LinkImageSource(Uri.parse('https://x.com/someone/status/12')));
    await waitFor(tester, () => tiles.evaluate().length == 2);
    expect(web.requests.last, 'https://pbs.twimg.com/media/c.jpg?name=orig');
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('searches with a pasted link', (tester) async {
    final harness = await mount(tester);
    final t = appStrings(tester).image_search;
    web.photos = ['https://pbs.twimg.com/media/a.jpg'];
    String? copied = 'just some text';
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async =>
          call.method == 'Clipboard.getData' ? {'text': copied} : null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    GoRouter.of(tester.element(postGrid().first))
        .push('/image_search')
        .ignore();
    await harness.pumpUntilFound(find.byType(ImageSearchPage));
    await harness.settle();

    Finder field() => find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    String text() => tester.widget<TextField>(field()).controller!.text;
    final search = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(FilledButton),
    );

    // Other copied text is left alone, and can't be searched.
    await tester.tap(find.widgetWithText(OutlinedButton, t.paste_link));
    await harness.settle();
    expect(text(), '');
    await tester.enterText(field(), 'not a link');
    await tester.tap(search);
    await harness.settle();
    expect(find.text(t.not_a_link), findsOneWidget);
    await tester.tap(find.byType(TextButton).last);
    await harness.settle();

    copied = 'look: https://x.com/someone/status/12';
    await tester.tap(find.byTooltip(t.paste_link));
    await harness.settle();
    expect(text(), 'https://x.com/someone/status/12');
    await tester.enterText(field(), 'x.com/someone/status/12');
    await tester.tap(search);
    await waitFor(tester, () => tiles.evaluate().length == 2);
    expect(web.requests, [
      'https://api.fxtwitter.com/2/status/12',
      'https://pbs.twimg.com/media/a.jpg?name=orig',
    ]);
    await harness.settle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('says so when a link has no picture', (tester) async {
    await mount(tester);
    shared.add(LinkImageSource(Uri.parse('https://x.com/someone/status/12')));
    await waitFor(
      tester,
      () => find
          .text(appStrings(tester).image_search.no_linked_media)
          .evaluate()
          .isNotEmpty,
    );
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('also uses SauceNAO once there is a key', (tester) async {
    final harness = await mount(tester);
    final t = appStrings(tester).image_search;
    shared.add(FileImageSource(file.path));
    await waitFor(tester, () => tiles.evaluate().length == 2);
    await harness.settle();

    await tester.tap(find.text(t.add_key));
    await harness.pumpUntilFound(find.text(t.key_description));
    await harness.settle();
    await tester.enterText(find.byType(TextField).last, ' key ');
    await tester.tap(find.text(appStrings(tester).generic.action.save));
    await waitFor(tester, () => sauceNao.requests == 1);
    await waitFor(
      tester,
      () => find.text(t.other_sources(n: 1)).evaluate().isNotEmpty,
    );
    expect(sauceNao.key, 'key');
    await tester.tap(find.text(t.other_sources(n: 1)));
    await harness.settle();
    expect(find.text('A cat · painter'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('opens from the search page and explains unreadable files', (
    tester,
  ) async {
    final harness = await mount(tester);
    final t = appStrings(tester).image_search;
    GoRouter.of(
      tester.element(postGrid().first),
    ).push('/search').ignore();
    await harness.pumpUntilFound(find.byType(ImageSearchButton));
    await harness.settle();
    await tester.tap(find.byType(ImageSearchButton));
    await harness.pumpUntilFound(find.byType(ImageSearchPage));
    expect(find.text(t.intro), findsOneWidget);

    shared.add(const FileImageSource('/missing.jpg'));
    await waitFor(tester, () => find.text(t.unreadable).evaluate().isNotEmpty);
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });
}

class _SauceNao implements HttpClientAdapter {
  var requests = 0;
  String? key;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests++;
    key = options.uri.queryParameters['api_key'];
    return ResponseBody.fromString(
      jsonEncode({
        'header': {'status': 0},
        'results': [
          {
            'header': {'similarity': '90.0'},
            'data': {
              'ext_urls': ['https://www.pixiv.net/artworks/9'],
              'title': 'A cat',
              'member_name': 'painter',
            },
          },
        ],
      }),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// Posts with [photos], and files with the bytes [1, 2, 3].
class _Web implements HttpClientAdapter {
  var photos = <String>[];

  /// Whether only the fallback can read the posts.
  var sensitive = false;
  final requests = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options.uri.toString());
    final json = {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    };
    switch (options.uri.host) {
      case 'api.fxtwitter.com' when sensitive:
        return ResponseBody.fromString(
          jsonEncode({'code': 404, 'message': 'NOT_FOUND'}),
          404,
          headers: json,
        );
      case 'api.fxtwitter.com':
        break;
      case 'api.vxtwitter.com':
        return ResponseBody.fromString(
          jsonEncode({
            'media_extended': [
              for (final url in photos)
                {'type': 'image', 'url': url, 'thumbnail_url': url},
            ],
          }),
          200,
          headers: json,
        );
      default:
        return ResponseBody.fromBytes([1, 2, 3], 200);
    }

    return ResponseBody.fromString(
      jsonEncode({
        'code': 200,
        'status': {
          'media': {
            'photos': [
              for (final url in photos) {'type': 'photo', 'url': url},
            ],
          },
        },
      }),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
