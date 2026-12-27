enum TagEditProblem {
  /// The profile isn't signed in on the site itself, an API key isn't enough.
  notSignedIn,

  /// The site gives this account no way to edit the post.
  notEditable,

  /// The site wants a person to solve a captcha on its own form.
  needsCaptcha,

  /// The site kept the tags as they were.
  notSaved,
}

class TagEditException implements Exception {
  const TagEditException(this.problem);

  final TagEditProblem problem;

  @override
  String toString() => 'TagEditException: ${problem.name}';
}

/// Changes the tags of posts on a site, for everyone.
abstract interface class TagEditor {
  /// The page with the site's own form, for when that has to be used.
  Uri formUri(int postId);

  /// The tags that the post has on the site right now.
  Future<Set<String>> load(int postId);

  /// Returns the tags that the site saved.
  Future<Set<String>> save(
    int postId, {
    required Set<String> added,
    required Set<String> removed,
  });
}

final _instruction = RegExp(
  r'^(-|~|(rating|parent|source|pool|title|user|id|md5|score|status):)',
);

/// The tags in what was typed. Leaves out what a site would take as an
/// instruction to change something other than the tags.
Set<String> parseTypedTags(String text) => {
  for (final tag in text.toLowerCase().split(RegExp(r'\s+')))
    if (tag.isNotEmpty && !_instruction.hasMatch(tag)) tag,
};
