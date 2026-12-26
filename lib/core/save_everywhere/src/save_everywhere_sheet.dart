// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../account_sync/providers.dart';
import '../../config_widgets/website_logo.dart';
import '../../configs/config/types.dart';
import '../../configs/manage/providers.dart';
import 'save_everywhere_settings.dart';

/// Completes with true if the user wants to save now, which is only offered
/// when [canSave] is true.
Future<bool> showSaveEverywhereSheet(
  BuildContext context, {
  bool canSave = false,
}) async =>
    await Kurumi.showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => SaveEverywhereSheet(canSave: canSave),
    ) ??
    false;

class SaveEverywhereSheet extends ConsumerWidget {
  const SaveEverywhereSheet({super.key, this.canSave = false});

  final bool canSave;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.save_everywhere;
    final theme = Theme.of(context);
    final settings =
        ref.watch(saveEverywhereSettingsProvider) ??
        const SaveEverywhereSettings();
    final notifier = ref.watch(saveEverywhereSettingsProvider.notifier);

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Text(t.title, style: theme.textTheme.titleLarge),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                      child: Text(
                        t.description,
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                    SwitchListTile(
                      title: Text(t.automatic),
                      subtitle: Text(t.automatic_description),
                      value: settings.automatic,
                      onChanged: (value) => unawaited(
                        notifier.save(settings.copyWith(automatic: value)),
                      ),
                    ),
                    SwitchListTile(
                      title: Text(context.t.account_sync.likes),
                      value: settings.likes,
                      onChanged: (value) => unawaited(
                        notifier.save(settings.copyWith(likes: value)),
                      ),
                    ),
                    SwitchListTile(
                      title: Text(context.t.account_sync.bookmarks),
                      value: settings.bookmarks,
                      onChanged: (value) => unawaited(
                        notifier.save(settings.copyWith(bookmarks: value)),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      child: Text(
                        t.sites,
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                    for (final site in ref.watch(booruConfigProvider))
                      _SiteTile(site: site, settings: settings),
                  ],
                ),
              ),
              if (canSave)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: FilledButton(
                    onPressed: settings.likes || settings.bookmarks
                        ? () {
                            // Remembers that the options were seen.
                            unawaited(notifier.save(settings));
                            Navigator.of(context).pop(true);
                          }
                        : null,
                    child: Text(t.save_now),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SiteTile extends ConsumerWidget {
  const _SiteTile({required this.site, required this.settings});

  final BooruConfig site;
  final SaveEverywhereSettings settings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = settings.includes(site);
    final cannotLike =
        selected &&
        settings.likes &&
        ref.watch(syncCanLikeProvider(site.auth)).valueOrNull == false;

    return CheckboxListTile(
      secondary: ConfigAwareWebsiteLogo.fromConfig(site.auth),
      title: Text(site.name),
      subtitle: cannotLike
          ? Text(context.t.save_everywhere.login_to_like)
          : null,
      value: selected,
      onChanged: (_) => unawaited(
        ref.read(saveEverywhereSettingsProvider.notifier).toggleSite(site),
      ),
    );
  }
}
