// Package imports:
import 'package:booru_clients/gelbooru.dart';

// Project imports:
import '../../../core/tags/edit/types.dart';

/// Edits tags on Gelbooru and the sites that run its software.
class GelbooruTagEditor implements TagEditor {
  const GelbooruTagEditor(this._client, {this.onSaved});

  final GelbooruClientTagEdit _client;
  final void Function(int postId)? onSaved;

  @override
  Uri formUri(int postId) => _client.editPageUri(postId: postId);

  @override
  Future<Set<String>> load(int postId) =>
      _translated(() => _client.getEditableTags(postId: postId));

  @override
  Future<Set<String>> save(
    int postId, {
    required Set<String> added,
    required Set<String> removed,
  }) async {
    final tags = await _translated(
      () => _client.editTags(postId: postId, added: added, removed: removed),
    );
    onSaved?.call(postId);
    return tags;
  }

  Future<T> _translated<T>(Future<T> Function() run) async {
    try {
      return await run();
    } on GelbooruTagEditException catch (e) {
      throw TagEditException(
        switch (e.problem) {
          GelbooruTagEditProblem.notLoggedIn => TagEditProblem.notSignedIn,
          GelbooruTagEditProblem.noForm => TagEditProblem.notEditable,
          GelbooruTagEditProblem.captcha => TagEditProblem.needsCaptcha,
          GelbooruTagEditProblem.unchanged => TagEditProblem.notSaved,
        },
      );
    }
  }
}
