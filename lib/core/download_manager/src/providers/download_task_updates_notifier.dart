// Riverpod owns this controller and closes it from the provider's onDispose.
// ignore_for_file: close_sinks

// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../../../foundation/filesystem.dart';
import '../../../cache/misc_data_store.dart';
import '../../../downloads/background/types.dart';
import '../data/file_downloader_task_client.dart';
import '../data/saved_downloads.dart';
import '../types/download_task_update.dart';

final downloadTaskUpdatesProvider =
    NotifierProvider<DownloadTaskUpdatesNotifier, DownloadTaskUpdateState>(
      DownloadTaskUpdatesNotifier.new,
    );

final downloadTaskStreamControllerProvider =
    Provider<StreamController<TaskUpdate>>((ref) {
      final controller = StreamController<TaskUpdate>.broadcast();

      ref.onDispose(() {
        unawaited(controller.close());
      });

      return controller;
    });

final downloadTaskStreamProvider = StreamProvider<TaskUpdate>((ref) {
  final controller = ref.watch(downloadTaskStreamControllerProvider);
  return controller.stream;
});

final downloadTaskEventIngressProvider = Provider<DownloadTaskEventIngress>(
  (ref) => DownloadTaskEventIngress(
    updateSnapshot: (update) =>
        ref.read(downloadTaskUpdatesProvider.notifier).addOrUpdate(update),
    publishStream: (update) =>
        ref.read(downloadTaskStreamControllerProvider).add(update),
  ),
  name: 'downloadTaskEventIngressProvider',
);

final taskFileSizeResolverProvider = FutureProvider.autoDispose
    .family<int, Task>((ref, task) {
      return ref.watch(downloadTaskClientProvider).fileSize(task);
    });

/// Publishes each platform event to both the retained snapshot and the stream.
/// The provider owns the broadcast controller; this ingress only writes to it.
final class DownloadTaskEventIngress {
  const DownloadTaskEventIngress({
    required void Function(TaskUpdate update) updateSnapshot,
    required void Function(TaskUpdate update) publishStream,
  }) : _updateSnapshot = updateSnapshot,
       _publishStream = publishStream;

  final void Function(TaskUpdate update) _updateSnapshot;
  final void Function(TaskUpdate update) _publishStream;

  void publish(TaskUpdate update) {
    _updateSnapshot(update);
    _publishStream(update);
  }
}

extension TaskX on Task {
  bool get isDefaultGroup => group == FileDownloader.defaultGroup;
}

class DownloadTaskUpdatesNotifier extends Notifier<DownloadTaskUpdateState> {
  static const _group = FileDownloader.defaultGroup;

  Timer? _saveTimer;

  @override
  DownloadTaskUpdateState build() {
    final store = ref.watch(miscDataStoreProvider);
    final saved = decodeDownloads(store.get(kSavedDownloadsKey));
    ref.onDispose(() => _saveTimer?.cancel());

    final unfinished = saved
        .whereType<TaskStatusUpdate>()
        .where((e) => !e.status.isFinalState)
        .toList();
    if (unfinished.isNotEmpty) {
      unawaited(Future(() => _checkUnfinished(unfinished)));
    }

    return DownloadTaskUpdateState(
      tasks: {if (saved.isNotEmpty) _group: saved},
    );
  }

  /// Finds out what became of downloads while the app was closed.
  Future<void> _checkUnfinished(List<TaskStatusUpdate> updates) async {
    final client = ref.read(downloadTaskClientProvider);
    final fs = ref.read(appFileSystemProvider);
    final checked = <TaskUpdate, TaskUpdate>{};

    try {
      final active = await client.activeTaskIds();
      for (final update in updates) {
        final task = update.task;
        if (active.contains(task.taskId)) continue;
        if (update.status == TaskStatus.paused &&
            await client.canResume(task)) {
          continue;
        }

        // Files only get their name once they are complete.
        final exists = fs.fileExistsSync(await client.filePath(task));
        checked[update] = exists
            ? TaskStatusUpdate(task, TaskStatus.complete)
            : TaskStatusUpdate(
                task,
                TaskStatus.failed,
                TaskException(kInterruptedDownload),
              );
      }
    } catch (_) {
      // They stay as they were saved.
      return;
    }
    if (checked.isEmpty) return;

    state = state.updateWith(_group, [
      // Skips the ones that were updated in the meantime.
      for (final update in state.all(_group))
        checked.entries
                .where((e) => identical(e.key, update))
                .firstOrNull
                ?.value ??
            update,
    ]);
    _save();
  }

  /// Saves the list soon, as many downloads can change at once.
  void _save() {
    if (_saveTimer?.isActive ?? false) return;

    final store = ref.read(miscDataStoreProvider);
    _saveTimer = Timer(const Duration(seconds: 1), () {
      unawaited(
        store.put(kSavedDownloadsKey, encodeDownloads(state.all(_group))),
      );
    });
  }

  void clear(
    String group, {
    void Function()? onFailed,
  }) {
    final newState = state.clear(group);

    if (newState != null) {
      state = newState;
      if (group == _group) _save();
    } else {
      onFailed?.call();
    }
  }

  void addOrUpdate(TaskUpdate update) {
    final totalTasks = state.tasks;
    final group = update.task.group;

    final updates = [...?totalTasks[group]];

    final index = updates.indexWhere((element) => element.task == update.task);

    if (index == -1) {
      updates.add(update);
    } else {
      updates[index] = update;
    }

    state = state.updateWith(group, updates);
    // Progress comes often, and isn't saved.
    if (group == _group && update is TaskStatusUpdate) _save();
  }
}
