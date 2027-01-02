// Dart imports:
import 'dart:convert';
import 'dart:typed_data';

// Package imports:
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

// Project imports:
import 'package:boorusama/core/my_lists/providers.dart';

class _Adapter implements HttpClientAdapter {
  _Adapter(this.answer);

  final (int, Object?) Function(RequestOptions options) answer;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final (status, body) = answer(options);
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

(ListFetcher, _Adapter) _fetcher(
  (int, Object?) Function(RequestOptions options) answer,
) {
  final container = ProviderContainer();
  addTearDown(container.dispose);
  final adapter = _Adapter(answer);
  container.read(listServiceDioProvider).httpClientAdapter = adapter;
  return (container.read(listFetcherProvider), adapter);
}

Matcher _fails(ListProblem problem) => throwsA(
  isA<ListServiceException>().having((e) => e.problem, 'problem', problem),
);

void main() {
  test('reads a list from AniList', () async {
    Map<String, Object?> entry(int id, String status, String? english) => {
      'status': status,
      'media': {
        'id': id,
        'format': id == 2 ? 'MUSIC' : 'TV',
        'coverImage': {'large': id == 3 ? 'nonsense' : 'https://a.test/$id'},
        'title': {'romaji': 'Romaji $id', 'english': english, 'native': '題$id'},
      },
    };
    final (fetch, adapter) = _fetcher(
      (_) => (
        200,
        {
          'data': {
            'MediaListCollection': {
              'lists': [
                {
                  'entries': [
                    entry(1, 'COMPLETED', 'English 1'),
                    entry(2, 'CURRENT', null),
                  ],
                },
                // A custom list.
                {
                  'entries': [
                    entry(1, 'COMPLETED', 'English 1'),
                    entry(3, 'PLANNING', null),
                  ],
                },
              ],
            },
          },
        },
      ),
    );

    final list = await fetch(ListService.anilist, 'someone');
    expect(list.map((e) => (e.id, e.name, e.status)), [
      ('1', 'English 1', AnimeStatus.completed),
      ('2', 'Romaji 2', AnimeStatus.watching),
      ('3', 'Romaji 3', AnimeStatus.planned),
    ]);
    expect(list.first.otherNames, ['Romaji 1', '題1']);
    expect(list.map((e) => e.isMusic), [false, true, false]);
    expect(list.map((e) => e.cover), [
      'https://a.test/1',
      'https://a.test/2',
      null,
    ]);
    expect((adapter.requests.single.data as Map)['variables'], {
      'user': 'someone',
    });
  });

  test('reads every page from MyAnimeList', () async {
    final (fetch, adapter) = _fetcher((options) {
      final offset = options.queryParameters['offset'] as int;
      return (
        200,
        {
          'data': [
            {
              'node': {
                'id': offset + 1,
                'title': 'Shingeki no Kyojin',
                'media_type': offset == 0 ? 'tv' : 'music',
                'main_picture': {'medium': 'https://a.test/m'},
                'alternative_titles': {
                  'synonyms': <String>[],
                  'en': 'Attack on Titan',
                  'ja': '進撃の巨人',
                },
              },
              'list_status': {'status': offset == 0 ? 'completed' : 'on_hold'},
            },
          ],
          'paging': {if (offset == 0) 'next': 'https://api.myanimelist.net/x'},
        },
      );
    });

    final list = await fetch(ListService.mal, 'some one', key: 'key');
    expect(list.map((e) => (e.id, e.status)), [
      ('1', AnimeStatus.completed),
      ('1001', AnimeStatus.paused),
    ]);
    expect(list.first.otherNames, ['Attack on Titan', '進撃の巨人']);
    expect(list.map((e) => e.isMusic), [false, true]);
    expect(list.first.cover, 'https://a.test/m');
    expect(adapter.requests, hasLength(2));
    expect(adapter.requests.first.headers['X-MAL-CLIENT-ID'], 'key');
    expect(adapter.requests.first.uri.path, '/v2/users/some%20one/animelist');
  });

  test('says what is wrong', () async {
    Map<String, Object?> error(String message) => {
      'data': null,
      'errors': [
        {'message': message},
      ],
    };
    for (final (answer, problem) in [
      ((404, error('User not found')), ListProblem.userNotFound),
      ((404, error('Private User')), ListProblem.private),
      ((429, error('Too Many Requests.')), ListProblem.unavailable),
      ((200, 'nonsense'), ListProblem.unavailable),
      (
        (
          200,
          {
            'data': {
              'MediaListCollection': {'lists': <Object>[]},
            },
          },
        ),
        ListProblem.empty,
      ),
    ]) {
      final (fetch, _) = _fetcher((_) => answer);
      await expectLater(fetch(ListService.anilist, 'a'), _fails(problem));
    }
    for (final (status, problem) in [
      (400, ListProblem.badKey),
      (403, ListProblem.private),
      (404, ListProblem.userNotFound),
      (500, ListProblem.unavailable),
    ]) {
      final (fetch, _) = _fetcher((_) => (status, {'error': 'x'}));
      await expectLater(
        fetch(ListService.mal, 'a', key: 'k'),
        _fails(problem),
      );
      await expectLater(
        fetch(ListService.mal, 'a'),
        _fails(ListProblem.badKey),
      );
    }
  });
}
