// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/shelf.dart' as shelf;

// Project imports:
import 'package:boorusama/core/backups/sources/providers.dart';
import 'package:boorusama/core/cache/providers.dart';
import 'package:boorusama/core/following/providers.dart';
import 'package:boorusama/foundation/filesystem.dart';
import 'package:boorusama/foundation/info/package_info.dart';

import '../../support/boorusama_test_runtime.dart';

void main() {
  final files = MemoryAppFileSystem();
  ProviderContainer device() {
    final container = ProviderContainer(
      overrides: [
        appVersionProvider.overrideWithValue(null),
        appFileSystemProvider.overrideWithValue(files),
        miscDataStoreProvider.overrideWithValue(MemoryMiscDataStore()),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('knows an artist by the names of every site', () async {
    final container = device();
    final notifier = container.read(followedArtistsProvider.notifier);
    await notifier.follow(['Some Artist', 'other']);
    await notifier.setSiteName('some_artist', 'b.test', 'some_artist_(b)');
    // Following them by the other name changes nothing.
    await notifier.follow(['some_artist_(b)']);

    // Read back from storage.
    container.invalidate(followedArtistsProvider);
    expect(container.read(followedArtistsProvider), const [
      FollowedArtist('other'),
      FollowedArtist('some_artist', siteNames: {'b.test': 'some_artist_(b)'}),
    ]);

    await notifier.unfollow(['some_artist_(b)']);
    expect(container.read(followedArtistsProvider), const [
      FollowedArtist('other'),
    ]);
  });

  test('moves followed artists to another device', () async {
    final old = device();
    await old.read(followedArtistsProvider.notifier).follow(['a', 'b']);
    await old
        .read(followedArtistsProvider.notifier)
        .setSiteName('a', 'b.test', 'a_2');
    final response = await old
        .read(followedArtistsBackupSourceProvider)
        .capabilities
        .server
        .export(shelf.Request('GET', Uri.parse('https://a.test/followed')));
    await files.writeString('/followed.json', await response.readAsString());

    final fresh = device();
    await fresh.read(followedArtistsProvider.notifier).follow(['b', 'c']);
    final import = await fresh
        .read(followedArtistsBackupSourceProvider)
        .capabilities
        .file!
        .prepareImport('/followed.json', null);
    await import.executeImport();

    expect(fresh.read(followedArtistsProvider), const [
      FollowedArtist('a', siteNames: {'b.test': 'a_2'}),
      FollowedArtist('b'),
      FollowedArtist('c'),
    ]);
  });
}
