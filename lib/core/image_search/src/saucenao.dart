// Dart imports:
import 'dart:typed_data';

// Package imports:
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../cache/providers.dart';

const kSauceNaoKeyUrl = 'https://saucenao.com/user.php?page=search-api';
const _kKeyStoreKey = 'saucenao_api_key';

/// Below this, results are rarely the same picture.
const _kMinSimilarity = 60.0;

final sauceNaoKeyProvider = NotifierProvider<SauceNaoKeyNotifier, String?>(
  SauceNaoKeyNotifier.new,
);

class SauceNaoKeyNotifier extends Notifier<String?> {
  @override
  String? build() =>
      _clean(ref.watch(miscDataStoreProvider).get(_kKeyStoreKey));

  Future<void> save(String key) {
    state = _clean(key);
    return ref.read(miscDataStoreProvider).put(_kKeyStoreKey, state ?? '');
  }

  String? _clean(String? key) => switch (key?.trim()) {
    null || '' => null,
    final key => key,
  };
}

/// Has no logger on purpose, since the key is part of the address.
final sauceNaoDioProvider = Provider<Dio>(
  (_) => Dio(
    BaseOptions(
      baseUrl: 'https://saucenao.com',
      connectTimeout: const Duration(seconds: 20),
      receiveTimeout: const Duration(seconds: 40),
      validateStatus: (_) => true,
    ),
  ),
);

enum SauceNaoProblem { invalidKey, limitReached, unavailable }

class SauceNaoException implements Exception {
  const SauceNaoException(this.problem);

  final SauceNaoProblem problem;
}

class SauceNaoResult {
  const SauceNaoResult({
    required this.similarity,
    required this.urls,
    required this.postIds,
    this.title,
    this.author,
  });

  final double similarity;
  final List<String> urls;

  /// Post IDs by the host of the site.
  final Map<String, int> postIds;
  final String? title;
  final String? author;
}

const _siteKeys = {
  'danbooru_id': 'danbooru.donmai.us',
  'gelbooru_id': 'gelbooru.com',
  'yandere_id': 'yande.re',
  'konachan_id': 'konachan.com',
  'e621_id': 'e621.net',
};

Future<List<SauceNaoResult>> searchSauceNao(
  Dio dio, {
  required String apiKey,
  required Uint8List image,
}) async {
  final Response<dynamic> response;
  try {
    response = await dio.post<dynamic>(
      '/search.php',
      queryParameters: {
        'output_type': 2,
        'db': 999,
        'numres': 16,
        'api_key': apiKey,
      },
      data: FormData.fromMap({
        'file': MultipartFile.fromBytes(image, filename: 'image.png'),
      }),
    );
  } on DioException {
    // Not rethrown, as it holds the address with the key.
    throw const SauceNaoException(SauceNaoProblem.unavailable);
  }

  return parseSauceNao(response.statusCode, response.data);
}

List<SauceNaoResult> parseSauceNao(int? statusCode, Object? data) {
  switch (statusCode) {
    case 401 || 403:
      throw const SauceNaoException(SauceNaoProblem.invalidKey);
    case 429:
      throw const SauceNaoException(SauceNaoProblem.limitReached);
  }

  if (data is! Map) {
    throw const SauceNaoException(SauceNaoProblem.unavailable);
  }
  if (data['results'] is! List) {
    // An empty search has no result list. Limits and problems can also be
    // reported with a normal status.
    final (status, message) = switch (data['header']) {
      final Map header => (
        int.tryParse('${header['status']}'),
        '${header['message'] ?? ''}'.toLowerCase(),
      ),
      _ => (null, ''),
    };
    if (message.contains('limit')) {
      throw const SauceNaoException(SauceNaoProblem.limitReached);
    }
    if (message.contains('key')) {
      throw const SauceNaoException(SauceNaoProblem.invalidKey);
    }
    if (status == null || status < 0) {
      throw const SauceNaoException(SauceNaoProblem.unavailable);
    }
    return const [];
  }

  return [
    for (final result in data['results'] as List)
      if (result case {'header': final Map header, 'data': final Map info})
        if (double.tryParse('${header['similarity']}') case final similarity?
            when similarity >= _kMinSimilarity)
          SauceNaoResult(
            similarity: similarity,
            urls: switch (info['ext_urls']) {
              final List urls => urls.whereType<String>().toList(),
              _ => const [],
            },
            postIds: {
              for (final MapEntry(:key, value: host) in _siteKeys.entries)
                if (int.tryParse('${info[key]}') case final id?) host: id,
            },
            title: _firstText(info, const [
              'title',
              'material',
              'source',
              'eng_name',
            ]),
            author: _firstText(info, const [
              'member_name',
              'creator',
              'author_name',
              'user_name',
            ]),
          ),
  ];
}

String? _firstText(Map<dynamic, dynamic> data, List<String> keys) {
  for (final key in keys) {
    final text = switch (data[key]) {
      final String text => text,
      final List list => list.whereType<String>().join(', '),
      _ => '',
    };
    if (text.trim().isNotEmpty) return text.trim();
  }

  return null;
}
