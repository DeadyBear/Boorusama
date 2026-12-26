// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../foundation/info/package_info.dart';
import '../../blacklists/providers.dart';
import '../../cache/providers.dart';
import '../../posts/hidden/providers.dart';
import '../utils/json_handler.dart';
import '../widgets/backup_restore_tile.dart';
import 'json_source.dart';

const kHiddenPostsBackupVersion = 1;

/// Hidden post IDs by site, and the names of hidden artists.
typedef HiddenPostsBackup = ({
  Map<String, Set<int>> posts,
  Set<String> artists,
});

class HiddenPostsBackupSource extends JsonBackupSource<HiddenPostsBackup> {
  HiddenPostsBackupSource(Ref ref)
    : super(
        id: 'hidden_posts',
        // After the blacklist, which hides the artists.
        priority: 3,
        version: kHiddenPostsBackupVersion,
        appVersion: ref.read(appVersionProvider),
        dataGetter: () async {
          await ref.read(globalBlacklistedTagsProvider.future);

          return (
            posts: {
              for (final site in hiddenPostsSitesOf(
                ref.read(miscDataStoreProvider),
              ))
                if (ref.read(hiddenPostsProvider(site)) case final ids
                    when ids.isNotEmpty)
                  site: ids.toSet(),
            },
            artists: ref.read(hiddenArtistsProvider).toSet(),
          );
        },
        executor: (data, _) => _merge(ref, data),
        handler: SingleHandler<HiddenPostsBackup>(
          parser: _parse,
          encoder: (data) => {
            'posts': {
              for (final MapEntry(key: site, value: ids) in data.posts.entries)
                site: ids.toList(),
            },
            'artists': data.artists.toList(),
          },
        ),
        ref: ref,
      );

  @override
  String get displayName => 'Hidden posts and artists';

  @override
  Widget buildTile(BuildContext context) => DefaultBackupTile(
    source: this,
    title: displayName,
    icon: KurumiIcons.hiddenLegacy.data,
  );
}

HiddenPostsBackup _parse(Map<String, dynamic> json) => switch (json) {
  {
    'posts': final Map<String, dynamic> posts,
    'artists': final List<dynamic> artists,
  } =>
    (
      posts: {
        for (final MapEntry(key: site, value: ids) in posts.entries)
          if (ids is List) site: ids.whereType<int>().toSet(),
      },
      artists: artists.whereType<String>().toSet(),
    ),
  _ => throw const FormatException('Not a list of hidden posts'),
};

/// Keeps what is hidden already.
Future<void> _merge(Ref ref, HiddenPostsBackup data) async {
  for (final MapEntry(key: site, value: ids) in data.posts.entries) {
    await ref.read(hiddenPostsProvider(site).notifier).hideAll(ids);
  }

  await ref.read(globalBlacklistedTagsProvider.future);
  final missing = data.artists.difference(
    ref.read(hiddenArtistsProvider).toSet(),
  );
  if (missing.isEmpty) return;

  final success = await ref
      .read(hiddenArtistNamesProvider.notifier)
      .hide(missing);
  if (!success) throw Exception('Could not hide every artist');
}
