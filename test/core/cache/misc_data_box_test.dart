// Dart imports:
import 'dart:io';

// Package imports:
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

// Project imports:
import 'package:boorusama/core/cache/misc_data_box.dart';
import 'package:boorusama/foundation/filesystem.dart';
import 'package:boorusama/foundation/loggers.dart';
import 'package:boorusama/foundation/utils/file_utils.dart';

void main() {
  late Directory root;
  late Directory cache;

  setUp(() {
    root = Directory.systemTemp.createTempSync('misc_data');
    cache = Directory('${root.path}/cache')..createSync();
    Hive.init((Directory('${root.path}/data')..createSync()).path);
  });

  tearDown(() async {
    await Hive.close();
    root.deleteSync(recursive: true);
  });

  Future<Box<String>> open() => openMiscDataBox(
    cachePath: cache.path,
    logger: MultiChannelLogger(loggers: const []),
  );

  test('survives clearing the cache', () async {
    await (await open()).put('followed_artists', 'someone');
    await clearCache(_CacheIn(cache.path));
    await Hive.close();

    expect((await open()).get('followed_artists'), 'someone');
  });

  test('moves what an older version kept in the cache, once', () async {
    final old = await Hive.openBox<String>('misc_data_v1', path: cache.path);
    await old.putAll({'followed_artists': 'someone', 'hidden_posts_x': '[1]'});
    await old.close();

    final box = await open();
    expect(box.get('followed_artists'), 'someone');
    expect(box.get('hidden_posts_x'), '[1]');
    expect(cache.listSync(), isEmpty);

    await box.put('hidden_posts_x', '[1,2]');
    await Hive.close();
    expect((await open()).get('hidden_posts_x'), '[1,2]');
  });

  test('newer data wins over what is left in the cache', () async {
    await (await open()).put('followed_artists', 'new');
    await Hive.close();
    final old = await Hive.openBox<String>('misc_data_v1', path: cache.path);
    await old.put('followed_artists', 'old');
    await old.close();

    expect((await open()).get('followed_artists'), 'new');
  });
}

class _CacheIn extends IoFileSystem {
  const _CacheIn(this.path);

  final String path;

  @override
  Future<String?> getTemporaryPath() async => path;
}
