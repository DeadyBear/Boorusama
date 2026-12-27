// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../foundation/info/package_info.dart';
import '../../following/providers.dart';
import '../utils/json_handler.dart';
import '../widgets/backup_restore_tile.dart';
import 'json_source.dart';

const kFollowedArtistsBackupVersion = 1;

class FollowedArtistsBackupSource
    extends JsonBackupSource<List<FollowedArtist>> {
  FollowedArtistsBackupSource(Ref ref)
    : super(
        id: 'followed_artists',
        priority: 3,
        version: kFollowedArtistsBackupVersion,
        appVersion: ref.read(appVersionProvider),
        dataGetter: () async => ref.read(followedArtistsProvider),
        // Keeps who is followed already.
        executor: (data, _) =>
            ref.read(followedArtistsProvider.notifier).addAll(data),
        handler: ListHandler<FollowedArtist>(
          parser: (json) => switch (FollowedArtist.fromJson(json)) {
            final artist? => artist,
            null => throw const FormatException('Not a followed artist'),
          },
          encoder: (artist) => artist.toJson(),
        ),
        ref: ref,
      );

  @override
  String get displayName => 'Followed artists';

  @override
  Widget buildTile(BuildContext context) => DefaultBackupTile(
    source: this,
    title: displayName,
    icon: KurumiIcons.person.data,
  );
}
