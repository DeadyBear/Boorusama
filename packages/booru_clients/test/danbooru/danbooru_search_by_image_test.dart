import 'dart:convert';
import 'dart:typed_data';

import 'package:booru_clients/danbooru.dart';
import 'package:dio/dio.dart';
import 'package:test/test.dart';

void main() {
  test('uploads the image and reads the scores', () async {
    final adapter = _Adapter();
    final client = DanbooruClient(
      baseUrl: 'https://danbooru.test/',
      dio: Dio(BaseOptions(baseUrl: 'https://danbooru.test/'))
        ..httpClientAdapter = adapter,
    );

    final results = await client.searchByImage([1, 2, 3]);

    expect(adapter.request!.method, 'POST');
    expect(adapter.request!.uri.path, '/iqdb_queries.json');
    expect(adapter.request!.uri.queryParameters, {'similarity': '40.0'});
    expect(adapter.body, contains('name="search[file]"'));
    expect(adapter.body, contains('name="search[limit]"'));
    expect(results.map((e) => e.score), [81.0, 45.5]);
    expect(results.first.post?.id, 7);
  });
}

class _Adapter implements HttpClientAdapter {
  RequestOptions? request;
  var body = '';

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    request = options;
    body = latin1.decode([
      await for (final chunk in requestStream!) ...chunk,
    ]);
    return ResponseBody.fromString(
      jsonEncode([
        {
          'post_id': 7,
          'score': 81,
          'post': {'id': 7},
        },
        {'post_id': 8, 'score': 45.5},
      ]),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
