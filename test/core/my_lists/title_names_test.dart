// Package imports:
import 'package:flutter_test/flutter_test.dart';

// Project imports:
import 'package:boorusama/core/my_lists/types.dart';
import 'package:boorusama/core/tags/tag/types.dart';

FoundTag _tag(
  String name, {
  String? alias,
  bool isSeries = true,
  int postCount = 1,
}) => (name: name, alias: alias, isSeries: isSeries, postCount: postCount);

void main() {
  test('the key of a title ignores how it is written', () {
    for (final (title, tag) in [
      ('K-On!', 'k-on!'),
      ('Pokémon', 'pokemon'),
      ('Monster', 'monster_(manga)'),
      ('Hunter x Hunter (2011)', 'hunter_x_hunter'),
      ('Re:Zero', 're:zero'),
      ('進撃の巨人', '進撃の巨人'),
    ]) {
      expect(titleKey(title), titleKey(tag), reason: title);
    }
    expect(titleKey('!!!'), '!!!');
    expect(titleKey('Persona 4'), isNot(titleKey('Persona 5')));
  });

  test('looks for the series of seasons, editions and subtitles', () {
    for (final (title, names) in [
      ('Frieren', ['Frieren']),
      (
        'Attack on Titan: The Final Season Part 2',
        ['Attack on Titan: The Final Season Part 2', 'Attack on Titan'],
      ),
      ('Mob Psycho 100 II', ['Mob Psycho 100 II', 'Mob Psycho 100']),
      ('Oshi no Ko 2nd Season', ['Oshi no Ko 2nd Season', 'Oshi no Ko']),
      (
        'The Witcher 3: Wild Hunt - Complete Edition',
        [
          'The Witcher 3: Wild Hunt - Complete Edition',
          'The Witcher 3: Wild Hunt',
          'The Witcher 3',
        ],
      ),
      (
        'Re:ZERO -Starting Life in Another World-',
        ['Re:ZERO -Starting Life in Another World-', 'Re:ZERO'],
      ),
      ('NieR:Automata', ['NieR:Automata']),
      ('86', ['86']),
      ('Hellsing Ultimate OVA', ['Hellsing Ultimate OVA', 'Hellsing Ultimate']),
      ('K-On! Movie', ['K-On! Movie', 'K-On!']),
      ('Fairy Tail OVA (2016)', ['Fairy Tail OVA', 'Fairy Tail']),
      (
        'Shokugeki no Souma: Specials',
        [
          'Shokugeki no Souma: Specials',
          'Shokugeki no Souma',
        ],
      ),
      (
        'Pokemon Movie 03: Emperor of the Crystal Tower',
        [
          'Pokemon Movie 03: Emperor of the Crystal Tower',
          'Pokemon',
        ],
      ),
      (
        'Spy x Family the Movie: Code White',
        [
          'Spy x Family the Movie: Code White',
          'Spy x Family',
        ],
      ),
      (
        'Attack on Titan Season 3 OAD',
        [
          'Attack on Titan Season 3 OAD',
          'Attack on Titan',
        ],
      ),
      (
        'Gekijouban Bleach: Memories of Nobody',
        [
          'Gekijouban Bleach: Memories of Nobody',
          'Bleach: Memories of Nobody',
          'Bleach',
        ],
      ),
      ('劇場版 呪術廻戦 0', ['劇場版 呪術廻戦 0', '呪術廻戦 0', '呪術廻戦']),
      ('鬼滅の刃 第2期', ['鬼滅の刃 第2期', '鬼滅の刃']),
      // Part of the name.
      ('Special A', ['Special A']),
      ('A Special Girl', ['A Special Girl']),
      ('Movie', ['Movie']),
      ('Final Fantasy VII', ['Final Fantasy VII']),
    ]) {
      expect(searchNamesOf(title), names, reason: title);
    }
  });

  test('only picks a series with the same name', () {
    // By another name of it, which other sites may use.
    expect(
      tagsNamed('Attack on Titan', [
        _tag('shingeki_no_kyojin', alias: 'attack_on_titan', postCount: 9),
        _tag('attack_on_titan_fan', postCount: 99),
      ]),
      ['shingeki_no_kyojin', 'attack_on_titan'],
    );
    // `monster` is a thing in images of everything.
    expect(
      tagsNamed('Monster', [
        _tag('monster', isSeries: false, postCount: 999),
        _tag('monster_(manga)', postCount: 5),
        _tag('monster_hunter_(series)', postCount: 500),
      ]),
      ['monster_(manga)'],
    );
    expect(tagsNamed('Another', [_tag('another_world')]), isEmpty);
  });

  test('tells songs from games and anime', () {
    final blur = [_tag('blur_(band)', postCount: 900)];
    expect(tagsNamed('Blur', blur), isEmpty);
    final mafia = [
      _tag('mafia_(vocaloid)', postCount: 900),
      _tag('mafia_(series)', postCount: 5),
    ];
    expect(tagsNamed('Mafia', mafia), ['mafia_(series)']);
    expect(tagsNamed('Mafia', mafia, isMusic: true), ['mafia_(vocaloid)']);
    // A writer is fine for a well-known series.
    expect(
      tagsNamed('Overlord', [_tag('overlord_(maruyama)', postCount: 5000)]),
      [
        'overlord_(maruyama)',
      ],
    );
    expect(
      tagsNamed('Overlord', [_tag('overlord_(nobody)', postCount: 9)]),
      isEmpty,
    );
    expect(tagsNamed('Modern Warfare', [_tag('modern_warfare_(2019)')]), [
      'modern_warfare_(2019)',
    ]);
  });

  test('drops songs that were found before', () {
    expect(withoutSongs('Blur', ['blur_(band)', 'ブラー']), isNull);
    expect(withoutSongs('Mafia', ['mafia', 'mafia_(vocaloid)']), ['mafia']);
    // Imported by the user.
    expect(withoutSongs('blur (band)', ['blur_(band)']), ['blur_(band)']);
    expect(withoutSongs('blur band', ['blur_(band)']), ['blur_(band)']);
    expect(withoutSongs('Nier', ['nier_(series)']), ['nier_(series)']);
    expect(withoutSongs('Lost', []), isEmpty);
    expect(withoutSongs('Lost', null), isNull);
  });

  test('reads titles from lines and CSV files', () {
    expect(
      parseTitles('1. Frieren\r\n- Elden Ring\n\n86\n• frieren \nSteins;Gate'),
      ['Frieren', 'Elden Ring', '86', 'Steins;Gate'],
    );
    // A comma in the first title doesn't make it a CSV file.
    expect(parseTitles('Oh, My Goddess\nNier'), ['Oh, My Goddess', 'Nier']);
    expect(
      parseTitles(
        '\uFEFFid,Name,Status\n1,"Ico, ""Remastered""",Done\n2,Okami,\n\n',
      ),
      ['Ico, "Remastered"', 'Okami'],
    );
  });
}
