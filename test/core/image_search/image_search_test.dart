// Dart imports:
import 'dart:typed_data';
import 'dart:ui' as ui;

// Package imports:
import 'package:flutter_test/flutter_test.dart';

// Project imports:
import 'package:boorusama/core/image_search/providers.dart';

Matcher _throwsProblem(SauceNaoProblem problem) => throwsA(
  isA<SauceNaoException>().having((e) => e.problem, 'problem', problem),
);

void main() {
  test('reads posts and links, and drops weak matches', () {
    final results = parseSauceNao(200, {
      'header': {'status': 0},
      'results': [
        {
          'header': {'similarity': '94.51'},
          'data': {
            'ext_urls': ['https://danbooru.donmai.us/post/show/5'],
            'danbooru_id': 5,
            'gelbooru_id': '6',
            'creator': 'someone',
          },
        },
        {
          'header': {'similarity': '80.1'},
          'data': {
            'ext_urls': ['https://www.pixiv.net/artworks/9'],
            'title': 'A cat',
            'member_name': 'painter',
          },
        },
        {
          'header': {'similarity': '41.0'},
          'data': {
            'ext_urls': ['https://example.com'],
          },
        },
      ],
    });

    expect(results, hasLength(2));
    expect(results.first.similarity, 94.51);
    expect(results.first.postIds, {
      'danbooru.donmai.us': 5,
      'gelbooru.com': 6,
    });
    expect(results.last.postIds, isEmpty);
    expect(results.last.title, 'A cat');
    expect(results.last.author, 'painter');
  });

  test('tells problems apart', () {
    expect(
      () => parseSauceNao(403, '<html>'),
      _throwsProblem(SauceNaoProblem.invalidKey),
    );
    expect(
      () => parseSauceNao(429, null),
      _throwsProblem(SauceNaoProblem.limitReached),
    );
    expect(
      () => parseSauceNao(200, {
        'header': {'status': -2, 'message': 'Search Rate Too High. Limit...'},
      }),
      _throwsProblem(SauceNaoProblem.limitReached),
    );
    expect(
      () => parseSauceNao(500, '<html>'),
      _throwsProblem(SauceNaoProblem.unavailable),
    );
    expect(
      parseSauceNao(200, {
        'header': {'status': 0},
      }),
      isEmpty,
    );
  });

  test('finds the link in a shared text', () {
    final cases = {
      'https://x.com/a/status/1?s=20': 'https://x.com/a/status/1?s=20',
      'Look at this (https://x.com/a/status/1).': 'https://x.com/a/status/1',
      'text https://a.test/b\nmore https://c.test': 'https://a.test/b',
      'no link here': null,
      '': null,
    };
    for (final MapEntry(key: text, value: link) in cases.entries) {
      expect(findLink(text)?.toString(), link, reason: text);
    }
    expect(findLink(null), isNull);
  });

  test('reads the pictures and videos of a post', () {
    final media = parsePost({
      'code': 200,
      'status': {
        'media': {
          'photos': [
            {'type': 'photo', 'url': 'https://pbs.twimg.com/media/a.jpg'},
          ],
          'videos': [
            {
              'type': 'video',
              'url': 'https://video.twimg.com/b.mp4',
              'thumbnail_url': 'https://pbs.twimg.com/b.jpg',
            },
          ],
        },
      },
    });
    expect(media.map((e) => (e.url, e.isVideo)), [
      ('https://pbs.twimg.com/media/a.jpg?name=orig', false),
      ('https://video.twimg.com/b.mp4', true),
    ]);

    final quoted = parsePost({
      'status': {
        'media': <String, dynamic>{},
        'quote': {
          'media': {
            'photos': [
              {'url': 'https://cdn.bsky.app/c'},
            ],
          },
        },
      },
    });
    expect(quoted.single.url, 'https://cdn.bsky.app/c');

    expect(parsePost({'code': 404, 'message': 'NOT_FOUND'}), isEmpty);
    expect(parsePost('<html>'), isEmpty);
  });

  test('reads the answer of the fallback', () {
    final media = parseFallbackPost({
      'media_extended': [
        {
          'type': 'image',
          'url': 'https://pbs.twimg.com/media/a.jpg',
          'thumbnail_url': 'https://pbs.twimg.com/media/a.jpg',
        },
        {'type': 'gif', 'url': 'https://video.twimg.com/b.mp4'},
      ],
    });
    expect(media.map((e) => (e.url, e.isVideo)), [
      ('https://pbs.twimg.com/media/a.jpg?name=orig', false),
      ('https://video.twimg.com/b.mp4', true),
    ]);

    final quoted = parseFallbackPost({
      'media_extended': <dynamic>[],
      'qrt': {
        'media_extended': [
          {'type': 'image', 'url': 'https://pbs.twimg.com/media/c.jpg'},
        ],
      },
    });
    expect(quoted, hasLength(1));
    expect(parseFallbackPost('Failed to scan your link!'), isEmpty);
  });

  test('finds the preview picture of a page', () {
    final page = Uri.parse('https://site.test/post/1');
    final found = findPreview(
      '<html><head><meta property="og:image" content="/pic.jpg?a=1&amp;b=2">'
      '</head></html>',
      page,
    );
    expect(found.single.url, 'https://site.test/pic.jpg?a=1&b=2');
    expect(found.single.page, page);
    expect(findPreview('<html></html>', page), isEmpty);
  });

  test('tells videos from images', () {
    List<int> container(String brand) => [
      0, 0, 0, 24, //
      ...'ftyp$brand'.codeUnits,
    ];

    expect(isVideoFile(container('isom')), isTrue);
    expect(isVideoFile(container('avif')), isFalse);
    expect(isVideoFile(container('heic')), isFalse);
    expect(isVideoFile([0x1A, 0x45, 0xDF, 0xA3, 0]), isTrue);
    expect(isVideoFile([0xFF, 0xD8, 0xFF, 0xE0]), isFalse);
    expect(isVideoFile('RIFF0000WEBP'.codeUnits), isFalse);
    expect(isVideoFile(const []), isFalse);
  });

  test('shrinks big images and refuses other files', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawPaint(ui.Paint());
    final big = await recorder.endRecording().toImage(1600, 800);
    final bytes = (await big.toByteData(format: ui.ImageByteFormat.png))!;

    final small = await shrinkImage(bytes.buffer.asUint8List());
    final codec = await ui.instantiateImageCodec(small);
    final image = (await codec.getNextFrame()).image;
    expect((image.width, image.height), (640, 320));

    await expectLater(
      shrinkImage(Uint8List.fromList([1, 2, 3])),
      throwsA(isA<NotAnImageException>()),
    );
  });
}
