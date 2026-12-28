// Dart imports:
import 'dart:async';

// Package imports:
import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../../foundation/loggers.dart';
import 'list_service.dart';
import 'my_lists.dart';
import 'title_matcher.dart';

const _kUpdateInterval = Duration(days: 1);

class ListUpdates extends Equatable {
  const ListUpdates({this.running = const {}, this.problems = const {}});

  /// Lists that are being updated, by ID.
  final Set<int> running;

  /// Why the last update of a list failed.
  final Map<int, ListProblem> problems;

  @override
  List<Object?> get props => [running, problems];
}

final listUpdaterProvider = NotifierProvider<ListUpdater, ListUpdates>(
  ListUpdater.new,
);

/// Keeps lists up to date with the sites they come from. Updates those that
/// are a day old when it's first used, so once after the app starts.
class ListUpdater extends Notifier<ListUpdates> {
  var _disposed = false;

  @override
  ListUpdates build() {
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    unawaited(Future.microtask(_updateOld));
    return const ListUpdates();
  }

  Future<void> _updateOld() async {
    if (_disposed) return;
    final now = DateTime.now();
    for (final list in ref.read(myListsProvider).lists) {
      final source = list.source;
      if (source == null) continue;

      final age = switch (source.updatedAt) {
        final date? => now.difference(date),
        null => _kUpdateInterval,
      };
      // The clock may have been set back.
      if (age >= _kUpdateInterval || age.isNegative) await update(list.id);
      if (_disposed) return;
    }
  }

  /// Reads the list again. What was there stays if that fails.
  Future<void> update(int id) async {
    final source = ref.read(myListsProvider).byId(id)?.source;
    if (source == null || state.running.contains(id)) return;

    state = ListUpdates(
      running: {...state.running, id},
      problems: {...state.problems}..remove(id),
    );
    ListProblem? problem;
    try {
      final anime = await ref.read(listFetcherProvider)(
        source.service,
        source.user,
        key: ref.read(malClientIdProvider),
      );
      if (_disposed) return;

      await ref.read(myListsProvider.notifier).takeOver(id, source, anime);
    } on ListServiceException catch (e) {
      if (_disposed) return;
      ref.read(loggerProvider).error('My lists', 'Update failed: $e');
      problem = e.problem;
    }
    if (_disposed) return;

    state = ListUpdates(
      running: {...state.running}..remove(id),
      problems: {...state.problems, id: ?problem},
    );
    unawaited(ref.read(titleMatcherProvider.notifier).start());
  }
}
