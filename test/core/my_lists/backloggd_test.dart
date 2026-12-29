// Package imports:
import 'package:flutter_test/flutter_test.dart';

// Project imports:
import 'package:boorusama/core/my_lists/src/backloggd.dart';

void main() {
  test('reads the answer however the browser encodes it', () {
    for (final answer in [
      '["Ico","ICO "," Okami"]',
      r'"[\"Ico\",\"ICO \",\" Okami\"]"',
      ['Ico', ' Okami'],
    ]) {
      expect(parseBackloggdGames(answer), ['Ico', 'Okami']);
    }
    for (final answer in [null, 'null', '', '{}', 0]) {
      expect(parseBackloggdGames(answer), isEmpty);
    }
  });

  test('knows the site', () {
    for (final (url, expected) in [
      ('https://backloggd.com/u/a/games/', true),
      ('https://www.backloggd.com/', true),
      ('http://backloggd.com/', false),
      ('https://backloggd.com.example.com/', false),
    ]) {
      expect(isBackloggd(Uri.parse(url)), expected, reason: url);
    }
  });
}
