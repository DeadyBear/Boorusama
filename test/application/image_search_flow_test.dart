// Dart imports:
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

// Package imports:
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// Project imports:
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
  late StreamController<FileImageSource> shared;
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
