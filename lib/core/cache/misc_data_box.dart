// Package imports:
import 'package:hive_ce/hive.dart';

// Project imports:
import '../../foundation/loggers.dart';

const _kBoxName = 'misc_data_v2';
const _kCachedBoxName = 'misc_data_v1';

/// Opens the box in the app's own storage, as it holds what the user chose,
/// such as followed artists and hidden posts.
///
/// It used to be in the cache directory at [cachePath], where clearing the
/// cache deleted it. Data still there is moved.
Future<Box<String>> openMiscDataBox({
  required String? cachePath,
  required Logger logger,
}) async {
  final box = await Hive.openBox<String>(_kBoxName);
  if (cachePath == null) return box;

  try {
    if (!await Hive.boxExists(_kCachedBoxName, path: cachePath)) return box;

    final cached = await Hive.openBox<String>(_kCachedBoxName, path: cachePath);
    await box.putAll({
      for (final key in cached.keys)
        if (!box.containsKey(key)) key: cached.get(key)!,
    });
    await box.flush();
    await cached.deleteFromDisk();
  } catch (e) {
    logger.error('MiscData', 'Could not move the cached data: $e');
  }

  return box;
}
