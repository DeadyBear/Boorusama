// Project imports:
import '../../search/queries/types.dart';
import '../../search/selected_tags/types.dart';

/// Turns a space separated query into the tags [language] understands.
///
/// Sites that allow spaces in tags get `long hair` for `long_hair`.
SearchTagSet multiSearchTags(String query, QueryLanguage language) {
  return SearchTagSet(language: language)..addTexts([
    for (final tag in splitMultiSearchQuery(query))
      if (_hasSpacesInTags(language)) tag.replaceAll('_', ' ') else tag,
  ]);
}

/// Turns the tags of a search on one site into tags for multi-search, where
/// spaces separate tags.
List<String> toMultiSearchTags(
  Iterable<String> tags,
  QueryLanguage language,
) => [
  for (final tag in tags)
    if (_hasSpacesInTags(language)) tag.replaceAll(' ', '_') else tag,
];

bool _hasSpacesInTags(QueryLanguage language) =>
    language.parseInput('a b').firstOrNull == 'a b';

List<String> splitMultiSearchQuery(String query) => [
  for (final tag in query.trim().split(RegExp(r'\s+')))
    if (tag.isNotEmpty) tag,
];
