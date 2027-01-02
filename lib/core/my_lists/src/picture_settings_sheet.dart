// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../config_widgets/website_logo.dart';
import '../../configs/config/types.dart';
import '../../configs/manage/providers.dart';
import '../../posts/rating/types.dart';
import 'picture_finder.dart';
import 'picture_settings.dart';
import 'rejected_pictures.dart';
import 'tag_picture.dart';

Future<void> showPictureSettingsSheet(BuildContext context) =>
    Kurumi.showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const PictureSettingsSheet(),
    );

class PictureSettingsButton extends StatelessWidget {
  const PictureSettingsButton({super.key});

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: context.t.my_lists.pictures.title,
    onPressed: () => unawaited(showPictureSettingsSheet(context)),
    icon: const KurumiIcon(KurumiIcons.options),
  );
}

/// Chooses where pictures come from. Nothing changes until it's saved, as every
/// picture is looked up again then.
class PictureSettingsSheet extends ConsumerStatefulWidget {
  const PictureSettingsSheet({super.key});

  @override
  ConsumerState<PictureSettingsSheet> createState() =>
      _PictureSettingsSheetState();
}

class _PictureSettingsSheetState extends ConsumerState<PictureSettingsSheet> {
  late PictureSettings _settings = ref.read(pictureSettingsProvider);
  late final _query = TextEditingController(text: _settings.query);

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _toggle(Rating rating) {
    final ratings = {..._settings.ratings};
    if (!ratings.remove(rating)) ratings.add(rating);
    // At least one has to be left.
    if (ratings.isEmpty) return;
    setState(() => _settings = _settings.copyWith(ratings: ratings));
  }

  void _save() {
    final settings = _settings;
    if (settings == ref.read(pictureSettingsProvider)) {
      ref.read(tagPicturesProvider.notifier).clear();
    } else {
      unawaited(ref.read(pictureSettingsProvider.notifier).save(settings));
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t.my_lists.pictures;
    final theme = Theme.of(context);
    final defaultSite = ref.watch(defaultPictureSiteProvider);
    final sites = ref.watch(booruConfigProvider);
    final selected = sites.any((e) => e.id == _settings.siteId)
        ? _settings.siteId
        : null;
    final changed = _settings != ref.watch(pictureSettingsProvider);
    final rejected = ref.watch(
      rejectedPicturesProvider.select(
        (e) => e.values.fold(0, (sum, posts) => sum + posts.length),
      ),
    );

    Widget heading(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(text, style: theme.textTheme.titleMedium),
    );

    return Padding(
      // Keeps the text field above the keyboard.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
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
                    padding: const EdgeInsets.only(top: 16),
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Text(t.title, style: theme.textTheme.titleLarge),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                        child: Text(
                          t.description,
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                      heading(t.site),
                      RadioGroup<int?>(
                        groupValue: selected,
                        onChanged: (id) => setState(
                          () =>
                              _settings = _settings.copyWith(siteId: () => id),
                        ),
                        child: Column(
                          children: [
                            RadioListTile<int?>(
                              value: null,
                              title: Text(t.automatic),
                              subtitle: defaultSite == null
                                  ? null
                                  : Text(defaultSite.name),
                            ),
                            for (final site in sites)
                              RadioListTile<int?>(
                                value: site.id,
                                title: Text(site.name),
                                secondary: ConfigAwareWebsiteLogo.fromConfig(
                                  site.auth,
                                ),
                              ),
                          ],
                        ),
                      ),
                      SwitchListTile(
                        title: Text(t.use_query),
                        subtitle: Text(t.use_query_description),
                        value: _settings.usesQuery,
                        onChanged: (value) => setState(
                          () =>
                              _settings = _settings.copyWith(usesQuery: value),
                        ),
                      ),
                      if (_settings.usesQuery)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                          child: TextField(
                            controller: _query,
                            autocorrect: false,
                            enableSuggestions: false,
                            onChanged: (value) => setState(
                              () => _settings = _settings.copyWith(
                                query: value.trim(),
                              ),
                            ),
                            decoration: InputDecoration(
                              labelText: t.query,
                              hintText: '$kPictureTag solo sort:score',
                              helperText: t.query_help(
                                tag: kPictureTag,
                                example: _settings.queryFor('hatsune_miku'),
                              ),
                              helperMaxLines: 5,
                            ),
                          ),
                        )
                      else ...[
                        KurumiSettingsTile<PictureSort>(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          title: Text(t.sort),
                          selectedOption: _settings.sort,
                          items: PictureSort.values,
                          onChanged: (sort) => setState(
                            () => _settings = _settings.copyWith(sort: sort),
                          ),
                          optionBuilder: (sort) => Text(switch (sort) {
                            PictureSort.score => t.sorts.score,
                            PictureSort.newest => t.sorts.newest,
                            PictureSort.random => t.sorts.random,
                          }),
                        ),
                        KurumiSettingsTile<int>(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          title: Text(t.limit),
                          subtitle: Text(t.limit_description),
                          selectedOption: _settings.limit,
                          items: kPictureLimits,
                          onChanged: (limit) => setState(
                            () => _settings = _settings.copyWith(limit: limit),
                          ),
                          optionBuilder: (limit) => Text('$limit'),
                        ),
                        heading(t.rating),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Wrap(
                            spacing: 8,
                            children: [
                              for (final rating in kPictureRatings)
                                FilterChip(
                                  label: Text(switch (rating) {
                                    Rating.general => t.ratings.general,
                                    Rating.sensitive => t.ratings.sensitive,
                                    Rating.questionable =>
                                      t.ratings.questionable,
                                    _ => t.ratings.explicit,
                                  }),
                                  selected: _settings.ratings.contains(rating),
                                  onSelected: (_) => _toggle(rating),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (rejected > 0)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: TextButton(
                      onPressed: () => unawaited(
                        ref.read(rejectedPicturesProvider.notifier).allowAll(),
                      ),
                      child: Text(t.allow_rejected(n: rejected)),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: FilledButton(
                    onPressed: _save,
                    child: Text(
                      changed ? context.t.generic.action.save : t.reload,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
