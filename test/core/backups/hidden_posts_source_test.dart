// Dart imports:
import 'dart:convert';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foundation/foundation.dart';
import 'package:shelf/shelf.dart' as shelf;

// Project imports:
import 'package:boorusama/core/backups/sources/providers.dart';
import 'package:boorusama/core/blacklists/providers.dart';
import 'package:boorusama/core/blacklists/types.dart';
import 'package:boorusama/core/cache/providers.dart';
import 'package:boorusama/core/posts/hidden/providers.dart';
import 'package:boorusama/foundation/filesystem.dart';
import 'package:boorusama/foundation/info/package_info.dart';

import '../../support/boorusama_test_runtime.dart';

void main() {
  test('moves hidden posts and artists to another device', () async {
    final files = MemoryAppFileSystem();
    ProviderContainer device() {
      final container = ProviderContainer(
        overrides: [
          appVersionProvider.overrideWithValue(null),
          appFileSystemProvider.overrideWithValue(files),
          miscDataStoreProvider.overrideWithValue(MemoryMiscDataStore()),
          globalBlacklistedTagsProvider.overrideWith(_Blacklist.new),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    Future<String> export(ProviderContainer container) async {
      final response = await container
          .read(hiddenPostsBackupSourceProvider)
          .capabilities
          .server
          .export(shelf.Request('GET', Uri.parse('https://a.test/hidden')));
      return response.readAsString();
    }

    final old = device();
    await old.read(hiddenPostsProvider('a.test').notifier).hideAll([1, 2]);
    await old.read(hiddenPostsProvider('b.test').notifier).hide(3);
    await old.read(hiddenArtistNamesProvider.notifier).hide({'someone'});
    await files.writeString('/hidden.json', await export(old));

    final fresh = device();
    await fresh.read(hiddenPostsProvider('a.test').notifier).hide(9);
    // Restoring twice changes nothing.
    for (var i = 0; i < 2; i++) {
      final import = await fresh
          .read(hiddenPostsBackupSourceProvider)
          .capabilities
          .file!
          .prepareImport('/hidden.json', null);
      await import.executeImport();
    }

    expect(fresh.read(hiddenPostsProvider('a.test')), {1, 2, 9}.toISet());
    expect(fresh.read(hiddenPostsProvider('b.test')), {3}.toISet());
    expect(fresh.read(hiddenArtistsProvider), {'someone'}.toISet());
    expect(
      (await fresh.read(globalBlacklistedTagsProvider.future)).map(
        (e) => e.name,
      ),
      ['someone'],
    );

    // Nothing hidden yet is fine, another kind of file isn't.
    expect(jsonDecode(await export(device())), isA<Map<String, dynamic>>());
    await files.writeString(
      '/other.json',
      '{"version":1,"exportVersion":null,"date":"2026-01-01T00:00:00.000",'
          '"data":[{"id":1}]}',
    );
    await expectLater(() async {
      final import = await fresh
          .read(hiddenPostsBackupSourceProvider)
          .capabilities
          .file!
          .prepareImport('/other.json', null);
      await import.executeImport();
    }(), throwsA(anything));
  });
}

class _Blacklist extends GlobalBlacklistedTagsNotifier {
  @override
  Future<IList<BlacklistedTag>> build() async => const IList.empty();

  @override
  Future<void> addTag(
    String tag, {
    void Function(BlacklistedTag)? onSuccess,
    void Function()? onError,
  }) async {
    final now = DateTime(2026);
    state = AsyncData(
      (await future).add(
        BlacklistedTag(
          id: 1,
          name: tag,
          isActive: true,
          createdDate: now,
          updatedDate: now,
        ),
      ),
    );
  }
}
