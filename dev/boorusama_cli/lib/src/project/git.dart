import 'dart:io';

import '../tool/tool_runner.dart';

final class GitInfo {
  const GitInfo({
    required this.commit,
    required this.branch,
    this.upstreamCommit,
  });

  final String commit;
  final String branch;

  /// The newest commit of the original project in this one, if known.
  final String? upstreamCommit;

  static Future<GitInfo> read(
    ToolRunner tools, {
    Map<String, String>? environment,
  }) async {
    final env = environment ?? Platform.environment;
    final commit =
        _override(env, 'BOORUSAMA_GIT_COMMIT') ??
        await tools.gitOutput(['rev-parse', 'HEAD']);
    final branch =
        _override(env, 'BOORUSAMA_GIT_BRANCH') ??
        await tools.gitOutput(['rev-parse', '--abbrev-ref', 'HEAD']);
    return GitInfo(
      commit: commit,
      branch: branch,
      upstreamCommit:
          _override(env, 'BOORUSAMA_UPSTREAM_COMMIT') ??
          await _mergeBase(tools),
    );
  }

  static Future<String?> _mergeBase(ToolRunner tools) async {
    try {
      final commit = await tools.gitOutput([
        'merge-base',
        'HEAD',
        'refs/remotes/origin/master',
      ]);
      return commit.isEmpty ? null : commit;
    } on Exception {
      // Such as a clone of a single branch.
      return null;
    }
  }

  static String? _override(Map<String, String> environment, String key) {
    final value = environment[key]?.trim();
    return value == null || value.isEmpty ? null : value;
  }
}
