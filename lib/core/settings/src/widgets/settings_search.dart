// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../account_sync/routes.dart';
import '../../../configs/config/providers.dart';
import '../../../configs/create/routes.dart';
import '../../../following/routes.dart';
import '../../../image_search/routes.dart';
import '../../../multi_search/widgets.dart';
import '../../../my_lists/routes.dart';
import '../../../my_lists/widgets.dart';
import '../../../premiums/providers.dart';
import '../../../save_everywhere/widgets.dart';
import '../../../upstream_updates/providers.dart';
import '../../../upstream_updates/routes.dart';
import 'settings_page_scaffold.dart';

/// Something the settings search can find.
class SettingsSearchItem {
  const SettingsSearchItem({
    required this.title,
    required this.location,
    this.keywords = '',
    this.destinationId,
    this.onOpen,
  });

  final String title;

  /// Where the setting is.
  final String location;

  /// Other words people may look for.
  final String keywords;

  /// The settings page it's on, or null if [onOpen] leads to it.
  final String? destinationId;
  final void Function(BuildContext context, WidgetRef ref)? onOpen;
}

/// Items with every word of [query], best matches first.
List<SettingsSearchItem> searchSettings(
  List<SettingsSearchItem> items,
  String query,
) {
  final text = query.trim().toLowerCase();
  final words = text.split(RegExp(r'\s+'));
  int rankOf(SettingsSearchItem item) => switch (item.title.toLowerCase()) {
    final title when title.startsWith(text) => 0,
    final title when title.contains(text) => 1,
    final title when words.every(title.contains) => 2,
    _ => 3,
  };

  final matches = [
    for (final item in items)
      if ('${item.title} ${item.location} ${item.keywords}'.toLowerCase()
          case final all when words.every(all.contains))
        item,
  ];

  return [
    for (var rank = 0; rank < 4; rank++)
      ...matches.where((item) => rankOf(item) == rank),
  ];
}

/// Every setting that can be found. Tests check that those with a page are
/// really on it.
List<SettingsSearchItem> settingsSearchItems(
  BuildContext context,
  WidgetRef ref,
  Iterable<SettingEntry> pages,
) {
  final t = context.t.settings;
  final booru = context.t.booru;
  final multi = context.t.multi_search;
  final titles = {for (final page in pages) page.id: page.title};

  List<SettingsSearchItem> on(String page, Map<String, String> settings) => [
    if (titles[page] case final location?)
      for (final MapEntry(key: title, value: keywords) in settings.entries)
        SettingsSearchItem(
          title: title,
          location: location,
          keywords: keywords,
          destinationId: page,
        ),
  ];

  // These are set for each site.
  List<SettingsSearchItem> inProfile(
    String tab,
    String name,
    Map<String, String> settings,
  ) => [
    for (final MapEntry(key: title, value: keywords) in settings.entries)
      SettingsSearchItem(
        title: title,
        location: '${ref.watchConfig.name} › $name',
        keywords: '$keywords profile site',
        onOpen: (context, ref) => goToUpdateBooruConfigPage(
          ref,
          config: ref.readConfig,
          initialTab: tab,
        ),
      ),
  ];

  SettingsSearchItem elsewhere(
    String title,
    String location,
    String keywords,
    void Function(BuildContext context, WidgetRef ref) onOpen,
  ) => SettingsSearchItem(
    title: title,
    location: location,
    keywords: keywords,
    onOpen: onOpen,
  );

  return [
    for (final page in pages)
      SettingsSearchItem(
        title: page.title,
        location: t.settings,
        keywords: switch (page.id) {
          'backup_and_restore' =>
            'export import transfer bookmarks favorite tags blacklist hidden '
                'posts artists profiles',
          'data_and_storage' => 'cache space clear',
          'privacy' => 'security lock',
          _ => '',
        },
        destinationId: page.id,
      ),
    ...on('appearance', {
      t.theme.theme: 'dark light black mode color',
      if (!ref.watch(hasPremiumProvider))
        t.theme.dynamic_color: 'material you wallpaper theme',
      t.image_grid.grid_size.grid_size: 'columns thumbnail size',
      t.image_list.image_list: 'masonry layout',
      t.image_grid.image_quality.image_quality: 'thumbnail resolution',
      t.result_layout.result_layout: 'infinite scroll pages pagination',
      t.performance.posts_per_page: 'limit count',
      t.appearance.show_scores: 'votes',
      context.t.bookmark_check.mark: 'icon thumbnail saved elsewhere',
      context.t.original_thumbnails.setting: 'quality blurry low resolution',
      context.t.manual_images.setting: 'data saver block preload tap',
      t.appearance.show_post_list_config_header: 'toolbar',
      t.appearance.blur_explicit_media: 'nsfw hide censor',
      t.image_grid.corner_radius: 'round',
      t.image_grid.spacing: 'gap grid',
      t.image_grid.padding: 'margin grid',
      t.image_grid.aspect_ratio: 'grid',
      t.appearance.booru_config_placement: 'site list side bottom',
      t.appearance.booru_config_label: 'site name',
    }),
    ...on('download', {
      t.download.path: 'folder location save directory',
      t.download.quality: 'original sample resolution',
      multi.bigger_copies.title: 'best quality size resolution larger',
      t.download.bookmark_on_download.title: 'save automatic',
      t.download.like_on_download.title: 'favorite favourite automatic',
      context.t.bulk_downloads.options.enable_notification: 'download',
      t.download.skip_existing_files: 'duplicate already',
      t.download.sidecar.title: 'metadata tags file json text',
    }),
    ...on('data_and_storage', {
      t.data_and_storage.video_cache_limit: 'size',
      t.data_and_storage.clear_cache_on_start_up: 'delete',
      t.data_and_storage.tag_cache: 'clear delete',
      t.data_and_storage.all_cache: 'clear delete',
      t.data_and_storage.bookmark_images: 'clear cache delete',
    }),
    ...on('search', {
      t.search.auto_focus_search_bar: 'keyboard',
      t.search.search_bar.scroll_behavior.persistent: 'sticky',
      t.search.search_bar.position.search_bar_position: 'top bottom',
      t.search.hide_bookmarked_posts_from_search_results: 'saved',
      t.favorite_on_bookmark.title: 'like heart automatic save',
    }),
    ...on('accessibility', {
      t.accessibility.reverseBooruConfigSelectorScrollDirection: 'site',
      t.accessibility.swipeAreaToOpenSidebar: 'drawer menu gesture',
      t.accessibility.reduce_animations: 'motion',
      t.accessibility.volume_navigation: 'buttons keys',
      t.accessibility.haptic_feedback.haptic_feedback: 'vibration',
    }),
    ...on('viewer', {
      t.image_details.ui_overlay.ui_overlay: 'full screen hide buttons',
      t.image_viewer.swipe_mode: 'horizontal vertical direction',
      t.image_viewer.slideshow_mode: 'automatic play',
      t.image_viewer.slideshow_interval: 'time seconds speed',
      t.image_viewer.slideshow_skip: 'transition animation',
      t.image_viewer.slideshow_video_behavior: '',
      t.image_viewer.video.video_player_engine: 'mpv mdk',
      t.image_viewer.auto_play_videos: 'automatic start',
      t.image_viewer.mute_video: 'sound audio volume',
      t.image_viewer.double_tap_seek: 'skip forward video',
      t.image_viewer.enable_video_cache: 'storage',
    }),
    ...on('privacy', {
      t.privacy.app_lock.title: 'pin fingerprint biometric password security',
      t.privacy.app_lock.hide_app_preview: 'recent apps screenshot',
      t.privacy.enable_incognito_keyboard: 'private',
    }),
    ...inProfile('listing', booru.listing.title, {
      booru.listing.thumbnail_primary_action: 'button favorite bookmark',
      booru.listing.thumbnail_secondary_action: 'button favorite bookmark',
    }),
    ...inProfile('download', booru.downloads.title, {
      booru.downloads.custom_filename_format: 'name rename token',
    }),
    ...inProfile('search', booru.search.title, {
      booru.search.blacklist: 'hide tags filter block',
      booru.search.include_in_search: 'always',
      booru.search.exclude_from_search: 'always blacklist',
      booru.content_filtering_label: 'rating nsfw safe explicit',
    }),
    ...inProfile('gestures', booru.gestures.title, {
      booru.gestures.title: 'double tap long press swipe',
    }),
    ...inProfile('viewer', t.image_viewer.image_viewer, {
      booru.viewer.auto_fetch_notes: 'translation',
    }),
    ...inProfile('network', booru.network.title, {
      booru.network.proxy.title: 'vpn blocked',
      booru.network.media_hosts.title: 'cdn blocked',
      booru.network.http.skip_cert_verification: 'ssl tls',
    }),
    if (ref.watch(showPremiumFeatsProvider))
      ...inProfile('appearance', booru.appearance.title, {
        booru.appearance.home_screen: 'start',
        booru.appearance.image_viewer_layout.title: 'buttons order rearrange',
      }),
    elsewhere(
      context.t.save_everywhere.title,
      context.t.account_sync.title,
      'automatic like bookmark other sites',
      (context, _) => unawaited(showSaveEverywhereSheet(context)),
    ),
    elsewhere(
      context.t.my_lists.pictures.title,
      context.t.my_lists.title,
      'character title thumbnail cover site source sort limit rating',
      (context, _) => unawaited(showPictureSettingsSheet(context)),
    ),
    elsewhere(
      context.t.my_lists.stats.title,
      context.t.my_lists.title,
      'statistics bookmark count top favorite character title artist',
      (_, ref) => goToBookmarkStatsPage(ref),
    ),
    elsewhere(
      context.t.account_sync.title,
      t.settings,
      'copy account favorites',
      (_, ref) => goToSyncPage(ref),
    ),
    elsewhere(
      context.t.remembered_likes.title,
      context.t.account_sync.title,
      'favorite heart import gelbooru rule34',
      (_, ref) => goToSyncPage(ref),
    ),
    elsewhere(
      multi.blacklists.title,
      multi.title,
      'hide tags filter blacklist',
      (context, _) => unawaited(showMultiSearchBlacklistSheet(context)),
    ),
    elsewhere(
      multi.translation.title,
      multi.title,
      'translate tag names ${multi.translation.tag_names}',
      (context, _) => unawaited(showTranslationSheet(context, query: '')),
    ),
    elsewhere(
      multi.thumbnail_buttons.title,
      multi.title,
      'action favorite bookmark',
      (context, _) => unawaited(showMultiSearchThumbnailSheet(context)),
    ),
    elsewhere(
      context.t.following.title,
      t.settings,
      'follow artist feed subscribe new posts',
      (_, ref) => goToFollowingPage(ref),
    ),
    elsewhere(
      context.t.following.favorites.title,
      context.t.my_lists.title,
      'feed characters titles newest following',
      (_, ref) => goToFavoritesFeedPage(ref),
    ),
    elsewhere(
      context.t.my_lists.title,
      t.settings,
      'anime games watched played filter only titles import',
      (_, ref) => goToMyListsPage(ref),
    ),
    elsewhere(
      context.t.image_search.title,
      t.settings,
      'reverse saucenao similar',
      (_, ref) => goToImageSearchPage(ref),
    ),
    if (ref.watch(upstreamCommitProvider) != null)
      elsewhere(
        context.t.upstream_updates.title,
        t.settings,
        'new version changes commits github master',
        (_, ref) => goToUpstreamUpdatesPage(ref),
      ),
  ];
}

class SettingsSearchField extends StatelessWidget {
  const SettingsSearchField({required this.controller, super.key});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
    child: ListenableBuilder(
      listenable: controller,
      builder: (context, _) => TextField(
        controller: controller,
        autocorrect: false,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          hintText: context.t.settings.find.hint,
          border: const OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(24)),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: const BorderRadius.all(Radius.circular(24)),
            borderSide: BorderSide(
              color: Kurumi.themeOf(context).colorScheme.primary,
              width: 3,
            ),
          ),
          prefixIcon: const KurumiIcon(KurumiIcons.search),
          suffixIcon: controller.text.isEmpty
              ? null
              : IconButton(
                  tooltip: context.t.generic.action.clear,
                  onPressed: controller.clear,
                  icon: const KurumiIcon(KurumiIcons.close),
                ),
        ),
      ),
    ),
  );
}

class SettingsSearchResults extends ConsumerWidget {
  const SettingsSearchResults({
    required this.query,
    required this.pages,
    required this.onOpenPage,
    super.key,
  });

  final String query;
  final Iterable<SettingEntry> pages;
  final ValueChanged<SettingsSearchItem> onOpenPage;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = searchSettings(
      settingsSearchItems(context, ref, pages),
      query,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              context.t.settings.find.no_results,
              textAlign: TextAlign.center,
            ),
          ),
        for (final item in items)
          ListTile(
            title: Text(item.title),
            subtitle: Text(item.location),
            onTap: () {
              FocusManager.instance.primaryFocus?.unfocus();
              if (item.onOpen case final open?) {
                open(
                  SettingsPageNavigationScope.applicationNavigatorOf(
                    context,
                  ).context,
                  ref,
                );
              } else {
                onOpenPage(item);
              }
            },
          ),
        const SizedBox(height: 16),
      ],
    );
  }
}
