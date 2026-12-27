// Package imports:
import 'package:equatable/equatable.dart';

/// A change on the master branch of the original project.
class UpstreamCommit extends Equatable {
  const UpstreamCommit({required this.sha, required this.title, this.date});

  final String sha;
  final String title;
  final DateTime? date;

  String get shortSha => sha.length <= 7 ? sha : sha.substring(0, 7);

  Map<String, dynamic> toJson() => {
    'sha': sha,
    'title': title,
    'date': date?.toIso8601String(),
  };

  static UpstreamCommit? fromJson(Object? json) => switch (json) {
    {'sha': final String sha, 'title': final String title} => UpstreamCommit(
      sha: sha,
      title: title,
      date: _dateOf(json['date']),
    ),
    _ => null,
  };

  static UpstreamCommit? fromGitHub(Object? json) => switch (json) {
    {
      'sha': final String sha,
      'commit': {'message': final String message, 'committer': final committer},
    } =>
      UpstreamCommit(
        sha: sha,
        title: message.trim().split('\n').first,
        date: _dateOf(switch (committer) {
          {'date': final date} => date,
          _ => null,
        }),
      ),
    _ => null,
  };

  @override
  List<Object?> get props => [sha, title, date];
}

DateTime? _dateOf(Object? value) =>
    value is String ? DateTime.tryParse(value) : null;
