// Dart imports:
import 'dart:async';
import 'dart:collection';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../../../boorus/engine/providers.dart';
import '../../../../configs/config/types.dart';
import '../types/post.dart';

final postCompleterProvider = Provider<PostCompleter>(PostCompleter.new);

/// Loads what a site left out when it listed a post, and remembers it.
class PostCompleter {
  PostCompleter(this._ref);

  static const _maxBackgroundRequests = 2;
  static const _maxRemembered = 500;

  final Ref _ref;
  final _done = <(String, int), Post>{};
  final _running = <(String, int), Future<Post>>{};
  final _waiting = Queue<Completer<void>>();
  var _requests = 0;

  bool isPartial(BooruConfigAuth config, Post post) =>
      _ref
          .read(booruEngineRegistryProvider)
          .getRepository(config.booruType)
          ?.isPartialPost(config, post) ??
      false;

  /// For a post that the user wants to see or save now.
  Future<Post> complete(BooruConfigAuth config, Post post) {
    final key = (config.url, post.id);
    if (_done[key] case final done?) return Future.value(done);

    return _running[key] ??= _load(config, post).whenComplete(() {
      // Not returned, as that would make it wait for itself.
      _running.remove(key);
    });
  }

  /// For posts that are nice to have, a few at a time. Null if [isCancelled]
  /// by the time it's their turn.
  Future<Post?> completeInBackground(
    BooruConfigAuth config,
    Post post, {
    required bool Function() isCancelled,
  }) async {
    if (_done[(config.url, post.id)] case final done?) return done;

    if (_requests >= _maxBackgroundRequests) {
      final turn = Completer<void>();
      _waiting.add(turn);
      await turn.future;
    } else {
      _requests++;
    }

    try {
      return isCancelled() ? null : await complete(config, post);
    } finally {
      if (_waiting.isEmpty) {
        _requests--;
      } else {
        _waiting.removeFirst().complete();
      }
    }
  }

  Future<Post> _load(BooruConfigAuth config, Post post) async {
    final repo = _ref
        .read(booruEngineRegistryProvider)
        .getRepository(config.booruType);
    if (repo == null) throw StateError('No repository for ${config.url}');

    final full = await repo.completePost(config, post);
    if (_done.length >= _maxRemembered) _done.remove(_done.keys.first);
    return _done[(config.url, post.id)] = full;
  }
}
