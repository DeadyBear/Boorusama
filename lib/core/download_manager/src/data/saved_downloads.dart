// Dart imports:
import 'dart:convert';

// Project imports:
import '../../../downloads/background/types.dart';
import '../../../http/client/types.dart';

const kSavedDownloadsKey = 'saved_downloads';

/// Only the newest ones are kept.
const kMaxSavedDownloads = 300;

/// What a download that was cut off by closing the app fails with.
const kInterruptedDownload = 'Interrupted when the app was closed';

/// Headers that would let others use the account.
const _privateHeaders = {'cookie', 'authorization'};

String encodeDownloads(List<TaskUpdate> updates) {
  final skipped = updates.length - kMaxSavedDownloads;

  return jsonEncode([
    for (final update in updates.skip(skipped > 0 ? skipped : 0))
      {
        'task': update.task
            .copyWith(
              headers: {
                for (final MapEntry(:key, :value)
                    in update.task.headers.entries)
                  if (!_privateHeaders.contains(key.toLowerCase())) key: value,
              },
            )
            .toJson(),
        ...switch (update) {
          TaskStatusUpdate(
            :final status,
            :final exception,
            :final responseHeaders,
          ) =>
            {
              'status': status.name,
              'exception': ?exception?.toJson(),
              'size': ?responseHeaders?[AppHttpHeaders.contentLengthHeader],
            },
          TaskProgressUpdate() => {'status': TaskStatus.running.name},
        },
      },
  ]);
}

/// Leaves out entries that can't be read.
List<TaskUpdate> decodeDownloads(String? json) {
  if (json == null) return [];

  final List<dynamic> entries;
  try {
    entries = jsonDecode(json) as List<dynamic>;
  } catch (_) {
    return [];
  }

  return entries.map(_decode).nonNulls.toList();
}

TaskUpdate? _decode(dynamic entry) {
  try {
    final {'task': Map<String, dynamic> task, 'status': String status} =
        entry as Map<String, dynamic>;
    final exception = entry['exception'];
    final size = entry['size'];

    return TaskStatusUpdate(
      Task.createFromJson(task),
      TaskStatus.values.byName(status),
      exception == null
          ? null
          : TaskException.fromJson(exception as Map<String, dynamic>),
      null,
      size == null ? null : {AppHttpHeaders.contentLengthHeader: '$size'},
    );
  } catch (_) {
    return null;
  }
}
