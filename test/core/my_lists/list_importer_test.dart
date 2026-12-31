// Package imports:
import 'package:flutter_test/flutter_test.dart';

// Project imports:
import 'package:boorusama/core/my_lists/src/list_importer.dart';

void main() {
  test('reads tags that a search leaves out', () {
    expect(
      parseTagList(
        '\uFEFF-toradora! -steins;gate -86_-eightysix- - -Naruto -naruto\n'
        "-suki_desu_ka?-tsurezure -shinryakusha!?-redline "
        '-assassin&#039;s_creed -aru?!',
      ),
      [
        'toradora!',
        'steins;gate',
        '86_-eightysix-',
        'naruto',
        'suki_desu_ka?',
        'tsurezure',
        'shinryakusha!?',
        'redline',
        "assassin's_creed",
        'aru?!',
      ],
    );
  });

  test('reads one tag per line, but no titles', () {
    expect(parseTagList('elden_ring\r\nnaruto\n'), ['elden_ring', 'naruto']);
    expect(parseTagList('Elden Ring\nNaruto'), isEmpty);
    expect(parseTagList(' \n'), isEmpty);
  });
}
