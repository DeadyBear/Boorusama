// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../../foundation/loggers.dart';
import '../../boorus/engine/providers.dart';
import '../../configs/config/types.dart';
import '../../configs/manage/providers.dart';
import '../../tags/tag/types.dart';
import 'my_lists.dart';
import 'title_names.dart';

/// Leaves the site room for the user's own requests.
const _kPace = Duration(milliseconds: 400);
const _kBatchSize = 10;

typedef TagLookup = Future<List<FoundTag>> Function(String name);

/// Looks for tags on a site that knows other names of a series. Null if the
/// user has no profile for one.
final tagLookupProvider = Provider<TagLookup?>((ref) {
  final registry = ref.watch(booruEngineRegistryProvider);

  for (final site in ref.watch(booruConfigProvider)) {
    final repo = registry.getRepository(site.auth.booruType);
    if (repo != null && repo.canFindTags) {
      return (name) => repo.findTags(ref, site.auth, name);
    }
  }
  return null;
});

/// Finds the characters of a series on the same site as [tagLookupProvider].
final characterLookupProvider = Provider<TagLookup?>((ref) {
  final registry = ref.watch(booruEngineRegistryProvider);

  for (final site in ref.watch(booruConfigProvider)) {
    final repo = registry.getRepository(site.auth.booruType);
    if (repo != null && repo.canFindTags) {
      return (tag) => repo.findCharacters(ref, site.auth, tag);
    }
  }
  return null;
});

/// Finds a picture of a character there, with the profile to load it with.
final characterPictureLookupProvider =
    Provider<
      ({BooruConfigAuth auth, Future<String?> Function(String tag) find})?
    >((ref) {
      final registry = ref.watch(booruEngineRegistryProvider);

      for (final site in ref.watch(booruConfigProvider)) {
        final repo = registry.getRepository(site.auth.booruType);
        if (repo != null && repo.canFindTags) {
          return (
            auth: site.auth,
            find: (tag) => repo.findPicture(ref, site.auth, tag),
          );
        }
      }
      return null;
    });

enum TitleMatchStatus { idle, running, failed, noSite }

typedef TitleMatchProgress = ({TitleMatchStatus status, int done, int total});

final titleMatcherProvider = NotifierProvider<TitleMatcher, TitleMatchProgress>(
  TitleMatcher.new,
);

/// Finds the tags of new titles, one after another.
class TitleMatcher extends Notifier<TitleMatchProgress> {
  Timer? _pause;
  Completer<void>? _waiting;
  var _disposed = false;

  @override
  TitleMatchProgress build() {
    _disposed = false;
    ref.onDispose(() {
      _disposed = true;
      _pause?.cancel();
      _endWait();
    });
    return (status: TitleMatchStatus.idle, done: 0, total: 0);
  }

  /// Goes on with the titles that weren't looked for yet.
  Future<void> start() async {
    if (state.status == TitleMatchStatus.running ||
        ref.read(myListsProvider).pending.isEmpty) {
      return;
    }

    final lookup = ref.read(tagLookupProvider);
    if (lookup == null) {
      state = (status: TitleMatchStatus.noSite, done: 0, total: 0);
      return;
    }

    final found = <String, List<String>>{};
    var done = 0;
    var status = TitleMatchStatus.idle;
    Future<void> save() async {
      if (found.isEmpty || _disposed) return;
      final batch = {...found};
      found.clear();
      await ref.read(myListsProvider.notifier).setFound(batch);
    }

    try {
      // Titles may be added meanwhile.
      while (!_disposed) {
        final pending = ref.read(myListsProvider).pending
          ..removeWhere((key, _) => found.containsKey(key));
        if (pending.isEmpty) break;

        state = (
          status: TitleMatchStatus.running,
          done: done,
          total: done + pending.length,
        );
        final MapEntry(:key, value: title) = pending.entries.first;
        found[key] = await _find(lookup, title);
        done++;
        if (found.length >= _kBatchSize) await save();
      }
    } catch (e) {
      if (_disposed) return;
      ref.read(loggerProvider).error('My lists', 'Looking for tags failed: $e');
      status = TitleMatchStatus.failed;
    }
    await save();
    if (!_disposed) state = (status: status, done: done, total: done);
  }

  Future<List<String>> _find(
    TagLookup lookup,
    ({List<String> names, bool isMusic}) title,
  ) async {
    for (final name in searchNamesOfAll(title.names)) {
      await _wait();
      if (_disposed) return const [];

      final tags = tagsNamed(
        name,
        await lookup(name),
        isMusic: title.isMusic,
      );
      if (tags.isNotEmpty) return tags;
    }
    return const [];
  }

  Future<void> _wait() {
    final waiting = _waiting = Completer<void>();
    _pause = Timer(_kPace, _endWait);
    return waiting.future;
  }

  void _endWait() {
    _waiting?.complete();
    _waiting = null;
  }
}
