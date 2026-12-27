String _normalize(String tag) => tag.trim().toLowerCase().replaceAll(' ', '_');

final _spaces = RegExp(r'\s+');

/// Finds items by their tags, without asking a site.
///
/// Items need every tag, and none of those with a minus in front. A tag that no
/// item has matches a part of others instead, so "hatsune" finds
/// "hatsune_miku".
class TagMatcher {
  const TagMatcher._(this._required, this._excluded);

  /// [among] are the tags of the items, to tell which tags exist.
  factory TagMatcher.parse(
    String query, {
    Iterable<Iterable<String>> among = const [],
  }) {
    final terms = query.split(_spaces).map(_normalize);
    final required = <String>{};
    final excluded = <String>{};
    for (final term in terms) {
      final isExcluded = term.startsWith('-');
      final tag = isExcluded ? term.substring(1) : term;
      if (tag.isNotEmpty) (isExcluded ? excluded : required).add(tag);
    }

    final missing = {...required, ...excluded};
    for (final tags in among) {
      if (missing.isEmpty) break;
      tags.map(_normalize).forEach(missing.remove);
    }
    _Term term(String tag) => (tag: tag, whole: !missing.contains(tag));

    return TagMatcher._(
      required.map(term).toList(),
      excluded.map(term).toList(),
    );
  }

  final List<_Term> _required;
  final List<_Term> _excluded;

  bool get isEmpty => _required.isEmpty && _excluded.isEmpty;

  bool matches(Iterable<String> tags) {
    if (isEmpty) return true;

    final names = tags.map(_normalize).toSet();
    bool has(_Term term) => term.whole
        ? names.contains(term.tag)
        : names.any((name) => name.contains(term.tag));

    return _required.every(has) && !_excluded.any(has);
  }
}

typedef _Term = ({String tag, bool whole});

/// The tag that is being typed, without a minus. Empty after a space.
String lastTagOf(String text) {
  final last = text.split(_spaces).last.toLowerCase();
  return last.startsWith('-') ? last.substring(1) : last;
}

/// Puts [tag] in place of the one being typed.
String completeLastTag(String text, String tag) {
  final start = text.lastIndexOf(_spaces) + 1;
  final minus = text.startsWith('-', start) ? '-' : '';
  return '${text.substring(0, start)}$minus$tag ';
}
