// Project imports:
import '../../multi_search/types.dart';

/// Tags that find posts by any of [artists].
List<String> anyArtistTags(SearchDialect? dialect, List<String> artists) {
  if (artists.length == 1) return artists;

  return switch (dialect) {
    // Kept in one piece, as the parts mean nothing alone.
    SearchDialect.gelbooru => ['{${artists.join(' ~ ')}}'],
    SearchDialect.gelbooruV2 => ['( ${artists.join(' ~ ')} )'],
    // Unlike "or", this works next to other tags without parentheses.
    _ => [for (final artist in artists) '~$artist'],
  };
}

/// How many artists to ask a site for at once.
int artistsPerSearch(SearchDialect? dialect, {required bool loggedIn}) =>
    switch (dialect) {
      SearchDialect.gelbooru || SearchDialect.gelbooruV2 => 20,
      // Free accounts get three tags, visitors two.
      SearchDialect.danbooru => loggedIn ? 3 : 2,
      SearchDialect.sankaku => 2,
      SearchDialect.other => 4,
      null => 1,
    };
