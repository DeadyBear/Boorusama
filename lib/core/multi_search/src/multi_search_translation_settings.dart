// Dart imports:
import 'dart:convert';

// Package imports:
import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../cache/providers.dart';
import '../../configs/config/types.dart';
import '../../configs/manage/providers.dart';
import '../../posts/hidden/providers.dart';
import '../../tags/metatag/providers.dart';
import 'multi_search_query.dart';
import 'multi_search_translation.dart';

const kMultiSearchTranslationKey = 'multi_search_translation';

class TranslationSettings extends Equatable {
  const TranslationSettings({this.enabled = true, this.tagNames = const []});

  final bool enabled;

  /// Tags the user matched between sites.
  final List<TagNames> tagNames;

  @override
  List<Object?> get props => [enabled, tagNames];
}

final translationSettingsProvider =
    NotifierProvider<TranslationSettingsNotifier, TranslationSettings>(
      TranslationSettingsNotifier.new,
    );

class TranslationSettingsNotifier extends Notifier<TranslationSettings> {
  @override
  TranslationSettings build() =>
      _decode(ref.watch(miscDataStoreProvider).get(kMultiSearchTranslationKey));

  Future<void> setEnabled({required bool enabled}) =>
      _save(TranslationSettings(enabled: enabled, tagNames: state.tagNames));

  /// Adds [names], in place of [old] if given.
  Future<void> saveNames(TagNames names, {TagNames? old}) => _save(
    TranslationSettings(
      enabled: state.enabled,
      tagNames: old != null && state.tagNames.contains(old)
          ? [for (final e in state.tagNames) e == old ? names : e]
          : [names, ...state.tagNames],
    ),
  );

  Future<void> removeNames(TagNames names) => _save(
    TranslationSettings(
      enabled: state.enabled,
      tagNames: [
        for (final e in state.tagNames)
          if (e != names) e,
      ],
    ),
  );

  Future<void> _save(TranslationSettings settings) {
    state = settings;
    return ref
        .read(miscDataStoreProvider)
        .put(
          kMultiSearchTranslationKey,
          jsonEncode({
            'enabled': settings.enabled,
            'tag_names': settings.tagNames,
          }),
        );
  }

  TranslationSettings _decode(String? value) {
    if (value == null) return const TranslationSettings();

    try {
      return switch (jsonDecode(value)) {
        {'enabled': final bool enabled, 'tag_names': final List names} =>
          TranslationSettings(
            enabled: enabled,
            tagNames: [
              for (final e in names)
                if (e is Map)
                  {
                    for (final MapEntry(:key, :value) in e.entries)
                      if (key is String && value is String) key: value,
                  },
            ],
          ),
        _ => const TranslationSettings(),
      };
    } on FormatException {
      return const TranslationSettings();
    }
  }
}

extension TagNamesSiteX on BooruConfig {
  /// Profiles of the same site share their tag names.
  String get tagNamesKey => auth.hiddenPostsSite;
}

/// Metatags of every site the user has a profile for.
final _knownMetatagsProvider = Provider<Set<String>>(
  (ref) => {
    for (final site in ref.watch(booruConfigProvider)) ...{
      ...?ref.watch(_siteMetatagsProvider(site.auth)),
      ...?SearchDialect.of(site.auth.booruType)?.otherMetatags,
    },
  },
);

final _siteMetatagsProvider = Provider.family<Set<String>?, BooruConfigAuth>(
  (ref, auth) => switch (ref.watch(metatagCatalogProvider(auth))) {
    final catalog? when catalog.metatags.isNotEmpty => {
      for (final tag in catalog.metatags) ...tag.names,
    },
    _ => null,
  },
);

final queryTranslatorProvider = Provider.family<QueryTranslator?, BooruConfig>((
  ref,
  site,
) {
  final settings = ref.watch(translationSettingsProvider);
  if (!settings.enabled) return null;

  return QueryTranslator(
    dialect: SearchDialect.of(site.auth.booruType),
    site: site.tagNamesKey,
    knownMetatags: ref.watch(_knownMetatagsProvider),
    siteMetatags: ref.watch(_siteMetatagsProvider(site.auth)),
    tagNames: settings.tagNames,
  );
});

typedef SiteQuery = ({BooruConfig site, TranslatedQuery query, bool changed});

/// What each of [sites] gets for the [text] the user typed.
List<SiteQuery> translateForSites(
  QueryTranslator? Function(BooruConfig site) translatorOf,
  Iterable<BooruConfig> sites,
  String text,
) {
  final tags = splitMultiSearchQuery(text);

  return [
    for (final site in sites)
      if (translatorOf(site)?.translate(tags) ?? TranslatedQuery(tags)
          case final query)
        (
          site: site,
          query: query,
          changed: query != TranslatedQuery(tags),
        ),
  ];
}
