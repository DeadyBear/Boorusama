// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../../downloads/background/types.dart';
import '../types/download_filter.dart';
import '../types/download_task_update.dart';
import 'download_task_updates_notifier.dart';

final downloadFilterProvider = StateProvider.family<DownloadFilter, String?>((
  ref,
  initialFilter,
) {
  return convertFilter(initialFilter);
});

final downloadGroupProvider = Provider<String>(
  (ref) => FileDownloader.defaultGroup,
  name: 'downloadGroupProvider',
);

final downloadFilteredProvider = Provider.family<List<TaskUpdate>, String?>(
  (ref, initialFilter) {
    final filter = ref.watch(downloadFilterProvider(initialFilter));
    final group = ref.watch(downloadGroupProvider);
    final state = ref.watch(downloadTaskUpdatesProvider);

    return switch (filter) {
      DownloadFilter.pending => state.pending(group),
      DownloadFilter.paused => state.paused(group),
      DownloadFilter.inProgress => state.inProgress(group),
      // These stay in the list, so the newest come first.
      DownloadFilter.completed => state.completed(group).reversed.toList(),
      DownloadFilter.failed => state.failed(group).reversed.toList(),
      DownloadFilter.canceled => state.canceled(group).reversed.toList(),
    };
  },
  dependencies: [
    downloadGroupProvider,
  ],
);
