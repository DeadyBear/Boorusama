// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../types/backup_data_source.dart';
import '../types/backup_registry.dart';
import 'blacklisted_tags_source.dart';
import 'bookmarks_source.dart';
import 'booru_configs_source.dart';
import 'choices_source.dart';
import 'downloads_source.dart';
import 'favorite_tags_source.dart';
import 'followed_artists_source.dart';
import 'hidden_posts_source.dart';
import 'liked_posts_source.dart';
import 'search_history_source.dart';
import 'settings_source.dart';

final booruConfigsBackupSourceProvider = Provider<BackupDataSource>((ref) {
  return BooruConfigsBackupSource(ref);
});

final settingsBackupSourceProvider = Provider<BackupDataSource>((ref) {
  return SettingsBackupSource(ref);
});

final favoriteTagsBackupSourceProvider = Provider<BackupDataSource>((ref) {
  return FavoriteTagsBackupSource(ref);
});

final blacklistedTagsBackupSourceProvider = Provider<BackupDataSource>((ref) {
  return BlacklistedTagsBackupSource(ref);
});

final searchHistoryBackupSourceProvider = Provider<BackupDataSource>((ref) {
  return SearchHistoryBackupSource(ref);
});

final downloadsBackupSourceProvider = Provider<BackupDataSource>((ref) {
  return DownloadsBackupSource(ref);
});

final bookmarksBackupSourceProvider = Provider<BackupDataSource>((ref) {
  return BookmarksBackupSource(ref);
});

final hiddenPostsBackupSourceProvider = Provider<BackupDataSource>((ref) {
  return HiddenPostsBackupSource(ref);
});

final followedArtistsBackupSourceProvider = Provider<BackupDataSource>((ref) {
  return FollowedArtistsBackupSource(ref);
});

final choicesBackupSourceProvider = Provider<BackupDataSource>((ref) {
  return ChoicesBackupSource(ref);
});

final likedPostsBackupSourceProvider = Provider<BackupDataSource>((ref) {
  return LikedPostsBackupSource(ref);
});

final backupRegistryProvider = Provider<BackupRegistry>((ref) {
  final registry = BackupRegistry()
    ..register(ref.read(booruConfigsBackupSourceProvider))
    ..register(ref.read(settingsBackupSourceProvider))
    ..register(ref.read(favoriteTagsBackupSourceProvider))
    ..register(ref.read(searchHistoryBackupSourceProvider))
    ..register(ref.read(downloadsBackupSourceProvider))
    ..register(ref.read(blacklistedTagsBackupSourceProvider))
    ..register(ref.read(hiddenPostsBackupSourceProvider))
    ..register(ref.read(followedArtistsBackupSourceProvider))
    ..register(ref.read(choicesBackupSourceProvider))
    ..register(ref.read(likedPostsBackupSourceProvider))
    ..register(ref.read(bookmarksBackupSourceProvider));
  return registry;
});

final allBackupSourcesProvider = Provider<void>((ref) {
  ref
    ..watch(booruConfigsBackupSourceProvider)
    ..watch(settingsBackupSourceProvider)
    ..watch(favoriteTagsBackupSourceProvider)
    ..watch(searchHistoryBackupSourceProvider)
    ..watch(downloadsBackupSourceProvider)
    ..watch(blacklistedTagsBackupSourceProvider)
    ..watch(hiddenPostsBackupSourceProvider)
    ..watch(followedArtistsBackupSourceProvider)
    ..watch(choicesBackupSourceProvider)
    ..watch(likedPostsBackupSourceProvider)
    ..watch(bookmarksBackupSourceProvider);
});
