// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

// Project imports:
import 'package:boorusama/core/cache/providers.dart';
import 'package:boorusama/core/upstream_updates/providers.dart';
import 'package:boorusama/foundation/loggers.dart';

import '../../support/boorusama_test_runtime.dart';

void main() {
  late MemoryMiscDataStore store;
  late List<UpstreamCommit> master;
  late int fetches;
  var offline = false;

  setUp(() {
    store = MemoryMiscDataStore();
    master = [_commit('base'), _commit('older')];
    fetches = 0;
    offline = false;
  });

  ProviderContainer container({String? base = 'base'}) {
    final container = ProviderContainer(
      overrides: [
        miscDataStoreProvider.overrideWithValue(store),
        loggerProvider.overrideWithValue(
          MultiChannelLogger(loggers: const []),
        ),
        upstreamCommitProvider.overrideWithValue(base),
        upstreamCommitsFetcherProvider.overrideWithValue((page) async {
          fetches++;
          if (offline) throw Exception('offline');
          return master.skip((page - 1) * 30).take(30).toList();
        }),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  Future<UpstreamUpdates> open(ProviderContainer container) async {
    container.read(upstreamUpdatesProvider);
    await pumpEventQueue();
    return container.read(upstreamUpdatesProvider);
  }

  test('finds what was added after the build, once', () async {
    expect((await open(container())).commits, isEmpty);

    store = MemoryMiscDataStore();
    master = [_commit('b'), _commit('a'), ...master];
    final first = container();
    final updates = await open(first);
    expect(updates.commits.map((e) => e.sha), ['b', 'a']);
    expect(updates.hasMore, isFalse);
    expect(updates.hasUnseen, isTrue);
    await first.read(upstreamUpdatesProvider.notifier).markSeen();

    // Remembered, and not asked again so soon.
    fetches = 0;
    final again = await open(container());
    expect(again.commits, updates.commits);
    expect(again.hasUnseen, isFalse);
    expect(fetches, 0);

    // Building with the changes starts over.
    final rebuilt = await open(container(base: 'b'));
    expect(rebuilt.commits, isEmpty);
    expect(fetches, 1);
  });

  test('looks at older pages, up to a limit', () async {
    master = [for (var i = 0; i < 40; i++) _commit('c$i'), ...master];
    expect((await open(container())).commits, hasLength(40));
    expect(fetches, 2);

    store = MemoryMiscDataStore();
    fetches = 0;
    master = [for (var i = 0; i < 500; i++) _commit('c$i'), ...master];
    final updates = await open(container());
    expect(updates.hasMore, isTrue);
    expect(updates.commits, hasLength(120));
    expect(fetches, 4);
  });

  test('keeps the last list when a check fails, and tries again', () async {
    offline = true;
    final box = container();
    final updates = await open(box);
    expect(updates.failed, isTrue);
    expect(updates.checkedAt, isNull);

    offline = false;
    master = [_commit('a'), ...master];
    await box.read(upstreamUpdatesProvider.notifier).check();
    offline = true;
    await box.read(upstreamUpdatesProvider.notifier).check();
    final last = box.read(upstreamUpdatesProvider);
    expect(last.failed, isTrue);
    expect(last.commits, hasLength(1));
  });

  test('can be turned off', () async {
    final box = container();
    await open(box);
    await box.read(upstreamUpdatesProvider.notifier).setAutomatic(false);
    fetches = 0;
    await open(container(base: 'other'));
    expect(fetches, 0);
  });

  test('reads commits from GitHub', () {
    final commit = UpstreamCommit.fromGitHub({
      'sha': '1234567890',
      'commit': {
        'message': 'fix: something\n\nDetails',
        'committer': {'date': '2026-12-01T10:00:00Z'},
      },
    });
    expect(commit?.title, 'fix: something');
    expect(commit?.shortSha, '1234567');
    expect(commit?.date, DateTime.utc(2026, 12, 1, 10));
    expect(UpstreamCommit.fromGitHub({'sha': 1}), isNull);
  });
}

UpstreamCommit _commit(String sha) => UpstreamCommit(sha: sha, title: sha);
