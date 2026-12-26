// Package imports:
import 'package:equatable/equatable.dart';

enum SyncStatus { running, waiting, paused, finished }

/// Why a sync stopped before the end.
enum SyncPause { user, interrupted, unauthorized, siteTrouble, likesRefused }

enum SyncStepKind { listLikes, copy }

/// Listing reads the likes of one site, given twice. Copying goes from one to
/// the other.
typedef SyncStep = ({SyncStepKind kind, int from, int to});

class SyncCounts extends Equatable {
  const SyncCounts({
    this.liked = 0,
    this.bookmarked = 0,
    this.alreadyThere = 0,
    this.missing = 0,
    this.withoutMd5 = 0,
    this.failed = 0,
  });

  factory SyncCounts.fromJson(Map<String, dynamic> json) => SyncCounts(
    liked: json['liked'] as int? ?? 0,
    bookmarked: json['bookmarked'] as int? ?? 0,
    alreadyThere: json['alreadyThere'] as int? ?? 0,
    missing: json['missing'] as int? ?? 0,
    withoutMd5: json['withoutMd5'] as int? ?? 0,
    failed: json['failed'] as int? ?? 0,
  );

  final int liked;
  final int bookmarked;

  /// Nothing to do, the other site has it liked and bookmarked already.
  final int alreadyThere;

  /// The other site doesn't have the image.
  final int missing;
  final int withoutMd5;
  final int failed;

  SyncCounts operator +(SyncCounts other) => SyncCounts(
    liked: liked + other.liked,
    bookmarked: bookmarked + other.bookmarked,
    alreadyThere: alreadyThere + other.alreadyThere,
    missing: missing + other.missing,
    withoutMd5: withoutMd5 + other.withoutMd5,
    failed: failed + other.failed,
  );

  Map<String, dynamic> toJson() => {
    'liked': liked,
    'bookmarked': bookmarked,
    'alreadyThere': alreadyThere,
    'missing': missing,
    'withoutMd5': withoutMd5,
    'failed': failed,
  };

  @override
  List<Object?> get props => [
    liked,
    bookmarked,
    alreadyThere,
    missing,
    withoutMd5,
    failed,
  ];
}

/// Everything needed to carry on with a sync after the app was closed.
class SyncJob extends Equatable {
  const SyncJob({
    required this.from,
    required this.to,
    required this.bothWays,
    required this.likes,
    required this.bookmarks,
    this.step = 0,
    this.position = 0,
    this.total,
    this.status = SyncStatus.running,
    this.pause,
    this.troubleSite,
    this.waitUntil,
    this.counts = const SyncCounts(),
    this.pages = const {},
    this.slowdowns = const {},
  });

  factory SyncJob.fromJson(Map<String, dynamic> json) => SyncJob(
    from: json['from'] as int,
    to: json['to'] as int,
    bothWays: json['bothWays'] as bool,
    likes: json['likes'] as bool,
    bookmarks: json['bookmarks'] as bool,
    step: json['step'] as int,
    position: json['position'] as int,
    total: json['total'] as int?,
    status: SyncStatus.values.byName(json['status'] as String),
    pause: switch (json['pause']) {
      final String name => SyncPause.values.byName(name),
      _ => null,
    },
    troubleSite: json['troubleSite'] as int?,
    waitUntil: switch (json['waitUntil']) {
      final int ms => DateTime.fromMillisecondsSinceEpoch(ms),
      _ => null,
    },
    counts: SyncCounts.fromJson(json['counts'] as Map<String, dynamic>),
    pages: _intMap(json['pages']),
    slowdowns: _intMap(json['slowdowns']),
  );

  static Map<int, int> _intMap(Object? json) => {
    for (final MapEntry(:key, :value)
        in ((json as Map<String, dynamic>?) ?? const {}).entries)
      int.parse(key): value as int,
  };

  /// Profile IDs.
  final int from;
  final int to;
  final bool bothWays;
  final bool likes;
  final bool bookmarks;

  /// Index in [steps].
  final int step;

  /// Pages listed or images handled in the current step.
  final int position;

  /// Images to handle in the current step, once known.
  final int? total;

  final SyncStatus status;
  final SyncPause? pause;

  /// The profile that caused the wait or pause.
  final int? troubleSite;

  /// No requests before this, even after a restart.
  final DateTime? waitUntil;
  final SyncCounts counts;

  /// Saved pages of likes by profile.
  final Map<int, int> pages;

  /// How often each profile's pace was halved because of rate limits.
  final Map<int, int> slowdowns;

  List<SyncStep> get steps => [
    if (likes) ...[
      (kind: SyncStepKind.listLikes, from: from, to: from),
      (kind: SyncStepKind.listLikes, from: to, to: to),
    ],
    (kind: SyncStepKind.copy, from: from, to: to),
    if (bothWays) (kind: SyncStepKind.copy, from: to, to: from),
  ];

  SyncStep? get currentStep => step < steps.length ? steps[step] : null;

  bool get isActive =>
      status == SyncStatus.running || status == SyncStatus.waiting;

  SyncJob copyWith({
    int? step,
    int? position,
    int? Function()? total,
    SyncStatus? status,
    SyncPause? Function()? pause,
    int? Function()? troubleSite,
    DateTime? Function()? waitUntil,
    SyncCounts? counts,
    Map<int, int>? pages,
    Map<int, int>? slowdowns,
  }) => SyncJob(
    from: from,
    to: to,
    bothWays: bothWays,
    likes: likes,
    bookmarks: bookmarks,
    step: step ?? this.step,
    position: position ?? this.position,
    total: total != null ? total() : this.total,
    status: status ?? this.status,
    pause: pause != null ? pause() : this.pause,
    troubleSite: troubleSite != null ? troubleSite() : this.troubleSite,
    waitUntil: waitUntil != null ? waitUntil() : this.waitUntil,
    counts: counts ?? this.counts,
    pages: pages ?? this.pages,
    slowdowns: slowdowns ?? this.slowdowns,
  );

  Map<String, dynamic> toJson() => {
    'from': from,
    'to': to,
    'bothWays': bothWays,
    'likes': likes,
    'bookmarks': bookmarks,
    'step': step,
    'position': position,
    'total': total,
    'status': status.name,
    'pause': pause?.name,
    'troubleSite': troubleSite,
    'waitUntil': waitUntil?.millisecondsSinceEpoch,
    'counts': counts.toJson(),
    'pages': pages.map((key, value) => MapEntry('$key', value)),
    'slowdowns': slowdowns.map((key, value) => MapEntry('$key', value)),
  };

  @override
  List<Object?> get props => [
    from,
    to,
    bothWays,
    likes,
    bookmarks,
    step,
    position,
    total,
    status,
    pause,
    troubleSite,
    waitUntil,
    counts,
    pages,
    slowdowns,
  ];
}
