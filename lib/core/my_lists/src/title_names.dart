// Package imports:
import 'package:collection/collection.dart';

// Project imports:
import '../../tags/tag/types.dart';

const _kAccents = {
  'à': 'a', 'á': 'a', 'â': 'a', 'ä': 'a', 'ã': 'a', 'å': 'a', 'ā': 'a', //
  'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e', 'ē': 'e', //
  'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i', 'ī': 'i', //
  'ò': 'o', 'ó': 'o', 'ô': 'o', 'ö': 'o', 'õ': 'o', 'ō': 'o', //
  'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u', 'ū': 'u', //
  'ç': 'c', 'ñ': 'n', '×': 'x',
};

final _notInKey = RegExp(r'[^\p{L}\p{N}]', unicode: true);
final _qualifier = RegExp(r'[\s_]*\([^()]*\)\s*$');
final _spaces = RegExp(r'\s+');

final _season = RegExp(
  r'[\s:\-–]+(?:'
  r'(?:the\s+)?final\s+season'
  r'|(?:season|part|cour)\s+(?:\d+|[ivx]+)'
  r'|\d+(?:st|nd|rd|th)\s+season'
  r')\b.*$',
  caseSensitive: false,
);
final _japaneseSeason = RegExp(r'\s*第?\d+期.*$');

/// Movies, OVAs and the like. The word has to end the name or be followed by a
/// number or subtitle, as it may also be part of a name.
final _extra = RegExp(
  r'[\s:\-–]+(?:the\s+)?(?:\d+(?:st|nd|rd|th)\s+)?'
  r'(?:movies?|films?|ovas?|oads?|onas?|(?:tv\s+)?specials?|recaps?|tv)'
  r'(?=\s*(?:$|\d|[:\-–(]|[ivx]+\b)).*$',
  caseSensitive: false,
);
final _moviePrefix = RegExp(
  r'^(?:(?:gekijou-?ban|eiga)[\s:]+|劇場版\s*|映画\s*)',
  caseSensitive: false,
);
final _edition = RegExp(
  r"[\s:\-–]+(?:(?:the\s+)?[\w']+\s+edition|remastered|remaster|remake"
  r"|director['’]s\s+cut)\s*$",
  caseSensitive: false,
);
final _sequel = RegExp(r'\s+(?:[02-9]|II|III|IV|V|VI)$');
final _subtitle = RegExp(r'\s*(?::\s|\s[-–~]).*$');

/// What stays the same however a title is written: with other punctuation, as a
/// tag, or with a note such as `(TV)` at the end.
String titleKey(String title) {
  final name = title.trim().toLowerCase();
  final short = name.replaceFirst(_qualifier, '');

  for (final text in [short, name]) {
    final key = text
        .split('')
        .map((e) => _kAccents[e] ?? e)
        .join()
        .replaceAll(_notInKey, '');
    if (key.isNotEmpty) return key;
  }
  return name;
}

/// Names to look for, best first. Later seasons and subtitles often share the
/// tag of the series.
List<String> searchNamesOf(String title) {
  final full = title.trim().replaceAll(_spaces, ' ');
  final name = full.replaceFirst(_qualifier, '');
  final base = name.isEmpty ? full : name;
  final short = [
    _moviePrefix,
    _edition,
    _season,
    _japaneseSeason,
    _extra,
  ].fold(base, (name, part) => name.replaceFirst(part, '').trim());

  final names = <String>[];
  for (final candidate in [
    base,
    short,
    short.replaceFirst(_sequel, ''),
    short.replaceFirst(_subtitle, ''),
  ]) {
    final trimmed = candidate.trim();
    if (trimmed.isNotEmpty &&
        names.none((e) => titleKey(e) == titleKey(trimmed))) {
      names.add(trimmed);
    }
  }
  return names;
}

/// [searchNamesOf] for a title with names in several languages.
List<String> searchNamesOfAll(List<String> titles) {
  final all = titles.map(searchNamesOf).toList();
  final keys = <String>{};
  return [
    // A whole name says more than a shortened one.
    for (final name in [
      for (final names in all) names.first,
      for (final names in all) ...names.skip(1),
    ])
      if (keys.add(titleKey(name))) name,
  ];
}

String normalizeTag(String tag) =>
    tag.trim().toLowerCase().replaceAll(_spaces, '_');

/// Notes that stand for music and the like. Boorus keep songs and bands with
/// series, and many are called like a game or an anime.
const _kSongNotes = {
  'vocaloid', 'song', 'band', 'album', 'music', 'single', 'idol', 'singer', //
  'group', 'zutomayo', 'eve', 'mili', 'tooboe', 'yoasobi', 'project_moon',
};

/// Notes that only tell a series apart from something else with its name.
final _seriesNote = RegExp(
  r'series|game|manga|anime|novel|movie|film|mmorpg|hentai|ova|comic|webtoon'
  r'|manhwa|manhua|cartoon|franchise|tv|show|\d{4}',
);

/// A note of someone's name also stands for small works nobody means by the
/// plain title, but for well-known ones too, like `overlord_(maruyama)`.
const _kMinPostsWithOtherNote = 1000;

final _note = RegExp(r'_\(([^()]*)\)$');

String? _noteOf(String tag) => _note.firstMatch(normalizeTag(tag))?.group(1);

/// Whether a tag stands for a song or a band, such as `blur_(band)`.
bool isSongTag(String tag) => _kSongNotes.contains(_noteOf(tag));

/// Drops songs from the tags that were found for a title that isn't one. Null
/// if it has to be looked for again. Tags the title is named after were put
/// there by the user.
List<String>? withoutSongs(String title, List<String>? tags) {
  if (tags == null || tags.isEmpty) return tags;

  String plain(String name) =>
      normalizeTag(name).replaceAll(RegExp('[()]'), '');
  bool isWrong(String tag) => isSongTag(tag) && plain(tag) != plain(title);
  // The others are other names of the first.
  if (isWrong(tags.first)) return null;

  return tags.whereNot(isWrong).toList();
}

bool _isMeant(FoundTag tag, {required bool isMusic}) {
  final note = _noteOf(tag.name);
  if (note == null || isMusic) return true;
  if (_kSongNotes.contains(note)) return false;

  return _seriesNote.hasMatch(note) || tag.postCount >= _kMinPostsWithOtherNote;
}

/// The tags of the series called [name], or none if [found] only has others.
List<String> tagsNamed(
  String name,
  Iterable<FoundTag> found, {
  bool isMusic = false,
}) {
  final key = titleKey(name);
  final best = maxBy(
    found.where(
      (e) =>
          e.isSeries &&
          _isMeant(e, isMusic: isMusic) &&
          (titleKey(e.name) == key ||
              switch (e.alias) {
                final alias? => titleKey(alias) == key,
                null => false,
              }),
    ),
    // For music, a song is more likely than a series of that name.
    (e) => e.postCount + (isMusic && isSongTag(e.name) ? 1e9 : 0),
  );
  if (best == null) return const [];

  return {
    normalizeTag(best.name),
    // Other sites may use the other name.
    if (best.alias case final alias?) normalizeTag(alias),
  }.toList();
}

final _bullet = RegExp(r'^(?:[-*•]\s+|\d+[.)]\s+)');

/// Reads titles, one per line, or the title column of a CSV file.
List<String> parseTitles(String text) {
  final clean = text.replaceFirst('\uFEFF', '');
  final titles = _titlesOfCsv(clean) ?? clean.split(RegExp(r'\r?\n'));

  final keys = <String>{};
  return [
    for (final title in titles)
      if (title.trim().replaceFirst(_bullet, '').trim() case final name
          when name.isNotEmpty && keys.add(titleKey(name)))
        name,
  ];
}

const _kTitleColumns = {'title', 'name', 'game', 'anime', 'game title'};

List<String>? _titlesOfCsv(String text) {
  final header = text.split(RegExp(r'\r?\n')).first;
  final separator = [
    ',',
    ';',
    '\t',
  ].firstWhereOrNull(header.contains);
  if (separator == null) return null;

  final column = _rowsOf(header, separator).first.indexWhere(
    (e) => _kTitleColumns.contains(e.trim().toLowerCase()),
  );
  if (column < 0) return null;

  return [
    for (final row in _rowsOf(text, separator).skip(1))
      if (row.length > column) row[column],
  ];
}

List<List<String>> _rowsOf(String text, String separator) {
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var quoted = false;

  void endCell() {
    row.add(cell.toString());
    cell.clear();
  }

  for (var i = 0; i < text.length; i++) {
    final char = text[i];
    if (quoted) {
      if (char != '"') {
        cell.write(char);
      } else if (i + 1 < text.length && text[i + 1] == '"') {
        cell.write('"');
        i++;
      } else {
        quoted = false;
      }
    } else if (char == '"') {
      quoted = true;
    } else if (char == separator) {
      endCell();
    } else if (char == '\n') {
      endCell();
      rows.add(row);
      row = [];
    } else if (char != '\r') {
      cell.write(char);
    }
  }
  endCell();
  rows.add(row);
  return rows;
}
