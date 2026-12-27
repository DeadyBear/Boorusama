// Dart imports:
import 'dart:async';
import 'dart:convert';

// Package imports:
import 'package:dio/dio.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../../foundation/loggers.dart';
import '../../../foundation/platform.dart';
import '../../../foundation/vendors/google/providers.dart';
import '../../cache/providers.dart';
import '../../http/client/providers.dart';
import '../../http/client/types.dart';
import 'upstream_commit.dart';

const _kStoreKey = 'upstream_updates';
const _kRepo = 'khoadng/Boorusama';
const _kPageSize = 30;
const _kMaxPages = 4;
const _kCheckInterval = Duration(hours: 12);
const _kUpstreamCommit = String.fromEnvironment('UPSTREAM_COMMIT');

String upstreamCommitUrl(UpstreamCommit commit) =>
    'https://github.com/$_kRepo/commit/${commit.sha}';

String upstreamCompareUrl(String base) =>
    'https://github.com/$_kRepo/compare/$base...master';

/// The commit of the original project this app was built from. Null if the
/// build didn't say.
final upstreamCommitProvider = Provider<String?>(
  (_) => _kUpstreamCommit.isEmpty ? null : _kUpstreamCommit,
);

/// Fetches a page of the latest commits on master, newest first.
final upstreamCommitsFetcherProvider =
    Provider<Future<List<UpstreamCommit>> Function(int page)>((ref) {
      final dio = newGenericDio(
        baseUrl: null,
        userAgent: ref.watch(defaultUserAgentProvider),
        logger: ref.watch(loggerProvider),
        protocolInfo: NetworkProtocolInfo.generic(
          appPlatform: ref.watch(appPlatformProvider),
          cronetAvailable: ref.watch(isCronetAvailableProvider),
        ),
      );
      ref.onDispose(dio.close);

      return (page) async {
        final response = await dio
            .get<Object?>(
              'https://api.github.com/repos/$_kRepo/commits',
              queryParameters: {
                'sha': 'master',
                'per_page': _kPageSize,
                'page': page,
              },
              options: Options(
                headers: {'Accept': 'application/vnd.github+json'},
              ),
            )
            .timeout(const Duration(seconds: 20));

        return switch (response.data) {
          final List<dynamic> commits => [
            for (final commit in commits) ?UpstreamCommit.fromGitHub(commit),
          ],
          _ => throw const FormatException('Not a list of commits'),
        };
      };
    });

class UpstreamUpdates extends Equatable {
  const UpstreamUpdates({
    this.commits = const [],
    this.hasMore = false,
    this.checkedAt,
    this.seen,
    this.automatic = true,
    this.checking = false,
    this.failed = false,
  });

  /// What isn't in this app yet, newest first.
  final List<UpstreamCommit> commits;

  /// Whether there are more than [commits].
  final bool hasMore;

  /// When the last successful check was.
  final DateTime? checkedAt;

  /// The newest commit the user has seen.
  final String? seen;
  final bool automatic;
  final bool checking;
  final bool failed;

  bool get hasUnseen => commits.isNotEmpty && commits.first.sha != seen;

  UpstreamUpdates copyWith({
    List<UpstreamCommit>? commits,
    bool? hasMore,
    DateTime? checkedAt,
    String? seen,
    bool? automatic,
    bool? checking,
    bool? failed,
  }) => UpstreamUpdates(
    commits: commits ?? this.commits,
    hasMore: hasMore ?? this.hasMore,
    checkedAt: checkedAt ?? this.checkedAt,
    seen: seen ?? this.seen,
    automatic: automatic ?? this.automatic,
    checking: checking ?? this.checking,
    failed: failed ?? this.failed,
  );

  @override
  List<Object?> get props => [
    commits,
    hasMore,
    checkedAt,
    seen,
    automatic,
    checking,
    failed,
  ];
}

final upstreamUpdatesProvider =
    NotifierProvider<UpstreamUpdatesNotifier, UpstreamUpdates>(
      UpstreamUpdatesNotifier.new,
    );

class UpstreamUpdatesNotifier extends Notifier<UpstreamUpdates> {
  Future<void>? _running;

  @override
  UpstreamUpdates build() {
    final saved = _load();
    if (saved.automatic && _isDue(saved.checkedAt)) {
      unawaited(Future.microtask(check));
    }
    return saved;
  }

  bool _isDue(DateTime? last) {
    if (last == null) return true;
    final age = DateTime.now().difference(last);
    // The clock may have been set back.
    return age >= _kCheckInterval || age.isNegative;
  }

  /// Joins the check that is already running, if any.
  Future<void> check() =>
      _running ??= _check().whenComplete(() => _running = null);

  Future<void> _check() async {
    final base = ref.read(upstreamCommitProvider);
    if (base == null) return;
    state = state.copyWith(checking: true, failed: false);

    try {
      final fetch = ref.read(upstreamCommitsFetcherProvider);
      final commits = <UpstreamCommit>[];
      var hasMore = true;
      for (var page = 1; page <= _kMaxPages && hasMore; page++) {
        final found = await fetch(page);
        if (found.isEmpty) throw const FormatException('No commits');
        for (final commit in found) {
          if (commit.sha == base) {
            hasMore = false;
            break;
          }
          commits.add(commit);
        }
      }

      state = state.copyWith(
        commits: commits,
        hasMore: hasMore,
        checkedAt: DateTime.now(),
        checking: false,
      );
      await _save();
    } catch (e) {
      ref
          .read(loggerProvider)
          .error('UpstreamUpdates', 'Check failed: ${e.runtimeType}');
      state = state.copyWith(checking: false, failed: true);
    }
  }

  Future<void> markSeen() async {
    if (!state.hasUnseen) return;
    state = state.copyWith(seen: state.commits.first.sha);
    await _save();
  }

  Future<void> setAutomatic(bool value) async {
    state = state.copyWith(automatic: value);
    await _save();
    if (value && _isDue(state.checkedAt)) await check();
  }

  UpstreamUpdates _load() {
    final value = ref.watch(miscDataStoreProvider).get(_kStoreKey);
    if (value == null) return const UpstreamUpdates();

    try {
      final json = jsonDecode(value);
      if (json is! Map<String, dynamic>) return const UpstreamUpdates();
      final settings = UpstreamUpdates(
        automatic: json['automatic'] != false,
        seen: switch (json['seen']) {
          final String seen => seen,
          _ => null,
        },
      );
      // The app was updated, so the list may not be right anymore.
      if (json['base'] != ref.watch(upstreamCommitProvider)) return settings;

      return settings.copyWith(
        commits: switch (json['commits']) {
          final List<dynamic> commits => [
            for (final commit in commits) ?UpstreamCommit.fromJson(commit),
          ],
          _ => null,
        },
        hasMore: json['hasMore'] == true,
        checkedAt: switch (json['checkedAt']) {
          final String date => DateTime.tryParse(date),
          _ => null,
        },
      );
    } on FormatException {
      return const UpstreamUpdates();
    }
  }

  Future<void> _save() => ref
      .read(miscDataStoreProvider)
      .put(
        _kStoreKey,
        jsonEncode({
          'base': ref.read(upstreamCommitProvider),
          'commits': state.commits,
          'hasMore': state.hasMore,
          'checkedAt': state.checkedAt?.toIso8601String(),
          'seen': state.seen,
          'automatic': state.automatic,
        }),
      );
}
