// Dart imports:
import 'dart:convert';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../cache/providers.dart';
import 'title_names.dart';

const kBackloggd = 'Backloggd';
const _kUserStoreKey = 'backloggd_user';

final backloggdUserProvider = NotifierProvider<BackloggdUserNotifier, String>(
  BackloggdUserNotifier.new,
);

class BackloggdUserNotifier extends Notifier<String> {
  @override
  String build() => ref.watch(miscDataStoreProvider).get(_kUserStoreKey) ?? '';

  Future<void> save(String user) {
    state = user;
    return ref.read(miscDataStoreProvider).put(_kUserStoreKey, user);
  }
}

Uri backloggdGamesUri(String user) => Uri(
  scheme: 'https',
  host: 'backloggd.com',
  pathSegments: ['u', user, 'games', ''],
);

bool isBackloggd(Uri? uri) =>
    uri != null &&
    uri.scheme == 'https' &&
    (uri.host == 'backloggd.com' || uri.host == 'www.backloggd.com');

/// Gives the names of the games on the page as JSON. Only reads what the user
/// has opened: the site has no export yet, and wants to be used through its own
/// pages.
const kBackloggdGamesScript = '''
(function () {
  function nameOf(card) {
    var text = card.querySelector('.game-text-centered');
    var name = text ? text.textContent.trim() : '';
    if (name) return name;
    var image = card.matches('img') ? card : card.querySelector('img[alt]');
    return image ? (image.getAttribute('alt') || '').trim() : '';
  }
  var cards = document.querySelectorAll('.game-cover');
  if (!cards.length) {
    cards = document.querySelectorAll('a[href*="/games/"] img[alt]');
  }
  return JSON.stringify(
    Array.prototype.map.call(cards, nameOf).filter(Boolean));
})()''';

/// Reads the answer of [kBackloggdGamesScript]. Some browsers encode it once
/// more.
List<String> parseBackloggdGames(Object? result) {
  var value = result;
  try {
    for (var i = 0; i < 2 && value is String; i++) {
      value = jsonDecode(value);
    }
  } on FormatException {
    return const [];
  }
  if (value is! List) return const [];

  final keys = <String>{};
  return [
    for (final name in value)
      if (name is String && name.trim().isNotEmpty && keys.add(titleKey(name)))
        name.trim(),
  ];
}
