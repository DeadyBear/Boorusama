/// A tag a site suggested for a name.
typedef FoundTag = ({
  String name,

  /// Another name that led to it, such as the English title of a series.
  String? alias,

  /// Whether it stands for a series or a game, and not for a thing in it.
  bool isSeries,
  int postCount,
});
