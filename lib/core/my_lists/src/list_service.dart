// Package imports:
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../cache/providers.dart';

const kMalApiUrl = 'https://myanimelist.net/apiconfig';
const _kMalKeyStoreKey = 'mal_client_id';
const _kMalPageSize = 1000;
const _kMaxMalPages = 20;

/// Sites that keep a list of the anime a user watched.
enum ListService {
  anilist('AniList'),
  mal('MyAnimeList');

  const ListService(this.title);

  final String title;

  static ListService? byName(Object? name) =>
      values.where((e) => e.name == name).firstOrNull;
}

enum AnimeStatus {
  completed,
  watching,
  paused,
  dropped,
  planned;

  static AnimeStatus? byName(Object? name) =>
      values.where((e) => e.name == name).firstOrNull;
}

typedef ListedAnime = ({
  String id,
  String name,
  List<String> otherNames,
  AnimeStatus status,
  bool isMusic,
  String? cover,
});

enum ListProblem { userNotFound, private, badKey, empty, unavailable }

class ListServiceException implements Exception {
  const ListServiceException(this.problem);

  final ListProblem problem;

  @override
  String toString() => 'ListServiceException(${problem.name})';
}

final malClientIdProvider = NotifierProvider<MalClientIdNotifier, String?>(
  MalClientIdNotifier.new,
);

class MalClientIdNotifier extends Notifier<String?> {
  @override
  String? build() =>
      _clean(ref.watch(miscDataStoreProvider).get(_kMalKeyStoreKey));

  Future<void> save(String key) {
    state = _clean(key);
    return ref.read(miscDataStoreProvider).put(_kMalKeyStoreKey, state ?? '');
  }

  String? _clean(String? key) => switch (key?.trim()) {
    null || '' => null,
    final key => key,
  };
}

/// Has no logger, since the key and the name of the user are in the requests.
final listServiceDioProvider = Provider<Dio>(
  (_) => Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 20),
      receiveTimeout: const Duration(seconds: 60),
      validateStatus: (_) => true,
    ),
  ),
);

typedef ListFetcher = Future<List<ListedAnime>> Function(
  ListService service,
  String user, {
  String? key,
});

/// Reads the whole public list of a user. Fails with a [ListServiceException].
final listFetcherProvider = Provider<ListFetcher>((ref) {
  final dio = ref.watch(listServiceDioProvider);

  return (service, user, {key}) async {
    final List<ListedAnime> list;
    try {
      list = switch (service) {
        ListService.anilist => await _fetchAniList(dio, user),
        ListService.mal => await _fetchMal(dio, user, key),
      };
    } on ListServiceException {
      rethrow;
    } catch (_) {
      throw const ListServiceException(ListProblem.unavailable);
    }
    if (list.isEmpty) throw const ListServiceException(ListProblem.empty);

    return list;
  };
});

/// https://docs.anilist.co
const _kAniListQuery = r'''
query ($user: String) {
  MediaListCollection(userName: $user, type: ANIME) {
    lists {
      entries {
        status
        media {
          id
          format
          title { romaji english native }
          coverImage { large }
        }
      }
    }
  }
}''';

Future<List<ListedAnime>> _fetchAniList(Dio dio, String user) async {
  final response = await dio.post<Object?>(
    'https://graphql.anilist.co',
    data: {
      'query': _kAniListQuery,
      'variables': {'user': user},
    },
    options: Options(headers: {'Accept': 'application/json'}),
  );

  final data = response.data;
  if (data case {'errors': [{'message': final String message}, ...]}) {
    throw ListServiceException(
      message.toLowerCase().contains('private')
          ? ListProblem.private
          : response.statusCode == 404
          ? ListProblem.userNotFound
          : ListProblem.unavailable,
    );
  }
  return parseAniList(data);
}

List<ListedAnime> parseAniList(Object? json) {
  if (json case {
    'data': {'MediaListCollection': {'lists': final List lists}},
  }) {
    // Custom lists repeat what is in the others.
    final anime = <String, ListedAnime>{};
    for (final list in lists) {
      if (list case {'entries': final List entries}) {
        for (final entry in entries) {
          if (entry case {
            'status': final String status,
            'media':
                {'id': final int id, 'title': final Map title} &&
                final Map media,
          }) {
            final names = _namesOf([
              title['english'],
              title['romaji'],
              title['native'],
            ]);
            if (names.isEmpty) continue;

            anime['$id'] = (
              id: '$id',
              name: names.first,
              otherNames: names.skip(1).toList(),
              status: switch (status) {
                'COMPLETED' || 'REPEATING' => AnimeStatus.completed,
                'PAUSED' => AnimeStatus.paused,
                'DROPPED' => AnimeStatus.dropped,
                'PLANNING' => AnimeStatus.planned,
                _ => AnimeStatus.watching,
              },
              isMusic: media['format'] == 'MUSIC',
              cover: _coverOf(media['coverImage']),
            );
          }
        }
      }
    }
    return anime.values.toList();
  }
  throw const FormatException('Not a list');
}

/// https://myanimelist.net/apiconfig/references/api/v2
Future<List<ListedAnime>> _fetchMal(Dio dio, String user, String? key) async {
  if (key == null) throw const ListServiceException(ListProblem.badKey);

  final anime = <ListedAnime>[];
  for (var page = 0; page < _kMaxMalPages; page++) {
    final response = await dio.get<Object?>(
      'https://api.myanimelist.net/v2/users/${Uri.encodeComponent(user)}'
      '/animelist',
      queryParameters: {
        'fields': 'list_status,alternative_titles,media_type,main_picture',
        'limit': _kMalPageSize,
        'offset': page * _kMalPageSize,
        'nsfw': true,
      },
      options: Options(headers: {'X-MAL-CLIENT-ID': key}),
    );
    final problem = switch (response.statusCode) {
      200 => null,
      400 || 401 => ListProblem.badKey,
      403 => ListProblem.private,
      404 => ListProblem.userNotFound,
      _ => ListProblem.unavailable,
    };
    if (problem != null) throw ListServiceException(problem);

    final (:list, :hasMore) = parseMalPage(response.data);
    anime.addAll(list);
    if (!hasMore) break;
  }
  return anime;
}

({List<ListedAnime> list, bool hasMore}) parseMalPage(Object? json) {
  if (json case {'data': final List data, 'paging': final Map paging}) {
    return (
      list: [
        for (final item in data)
          if (item case {
            'node':
                {'id': final int id, 'title': final String title} &&
                final Map node,
            'list_status': {'status': final String status},
          })
            (
              id: '$id',
              name: title,
              otherNames: _namesOf([
                if (node['alternative_titles'] case final Map titles) ...[
                  titles['en'],
                  titles['ja'],
                ],
              ]).where((e) => e != title).toList(),
              status: switch (status) {
                'completed' => AnimeStatus.completed,
                'on_hold' => AnimeStatus.paused,
                'dropped' => AnimeStatus.dropped,
                'plan_to_watch' => AnimeStatus.planned,
                _ => AnimeStatus.watching,
              },
              isMusic: node['media_type'] == 'music',
              cover: _coverOf(node['main_picture']),
            ),
      ],
      hasMore: paging['next'] != null,
    );
  }
  throw const FormatException('Not a list');
}

String? _coverOf(Object? pictures) => switch (pictures) {
  {'large': final String url} when url.startsWith('https://') => url,
  {'medium': final String url} when url.startsWith('https://') => url,
  _ => null,
};

List<String> _namesOf(List<Object?> names) => {
  for (final name in names)
    if (name is String && name.trim().isNotEmpty) name.trim(),
}.toList();
