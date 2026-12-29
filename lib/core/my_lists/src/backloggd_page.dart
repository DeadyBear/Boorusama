// Dart imports:
import 'dart:async';

// Flutter imports:
import 'package:flutter/foundation.dart';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../foundation/browser/providers.dart';
import '../../../foundation/browser/types.dart';
import '../../widgets/embedded_browser_host.dart';
import 'backloggd.dart';
import 'my_lists.dart';
import 'name_dialog.dart';
import 'title_matcher.dart';
import 'title_names.dart';

const _kReadInterval = Duration(seconds: 1);

/// Asks whose games to open. Null if it was cancelled.
Future<String?> askBackloggdUser(BuildContext context, WidgetRef ref) async {
  final t = context.t.my_lists;
  final user = await showListNameDialog(
    context,
    title: t.backloggd.from,
    description: t.backloggd.description,
    label: t.sync.user,
    action: t.backloggd.open,
    initialName: ref.read(backloggdUserProvider),
  );
  if (user == null || !context.mounted) return null;

  await ref.read(backloggdUserProvider.notifier).save(user);
  return user;
}

/// Shows the games of a user on Backloggd, to add those on the page to a list.
class BackloggdPage extends ConsumerStatefulWidget {
  const BackloggdPage({required this.listId, required this.user, super.key});

  final int listId;
  final String user;

  @override
  ConsumerState<BackloggdPage> createState() => _BackloggdPageState();
}

class _BackloggdPageState extends ConsumerState<BackloggdPage> {
  late final Uri _uri = backloggdGamesUri(widget.user);
  EmbeddedBrowserSession? _session;
  Timer? _timer;
  var _games = const <String>[];
  var _loading = true;
  var _reading = false;
  var _failed = false;

  @override
  void initState() {
    super.initState();
    // The site changes its pages without a new load, which isn't reported.
    _timer = Timer.periodic(_kReadInterval, (_) => unawaited(_read()));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _read() async {
    final session = _session;
    if (session == null || _reading) return;

    _reading = true;
    var games = const <String>[];
    try {
      // The user may have followed a link to another site.
      if (isBackloggd(await session.currentUri())) {
        games = parseBackloggdGames(
          await session.evaluateJavaScript(kBackloggdGamesScript),
        );
      }
    } catch (_) {
      // The page is being replaced. The next read gets the new one.
    } finally {
      _reading = false;
    }
    if (!mounted || listEquals(games, _games)) return;

    setState(() => _games = games);
  }

  /// The button tells how it went, as a message would be in its way.
  Future<void> _add(List<String> games) async {
    await ref.read(myListsProvider.notifier).addTitles(widget.listId, games);
    if (!mounted) return;

    unawaited(ref.read(titleMatcherProvider.notifier).start());
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t.my_lists.backloggd;
    final list = ref.watch(myListsProvider).byId(widget.listId);
    final known = {for (final title in list?.counted ?? []) title.key};
    final fresh = [
      for (final game in _games)
        if (!known.contains(titleKey(game))) game,
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text(kBackloggd),
        actions: [
          IconButton(
            tooltip: context.t.tag_edit.browser_reload,
            onPressed: _session == null
                ? null
                : () => unawaited(_session?.load(_uri)),
            icon: const KurumiIcon(KurumiIcons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_loading && !_failed) const LinearProgressIndicator(),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                _failed
                    ? context.t.my_lists.sync.problems.unavailable(
                        service: kBackloggd,
                      )
                    : t.steps,
              ),
            ),
            Expanded(
              child: EmbeddedBrowserHost(
                factory: ref.watch(embeddedBrowserFactoryProvider),
                initialUri: _uri,
                onReady: (session) async {
                  if (mounted) setState(() => _session = session);
                },
                onSessionClosing: () => _session = null,
                onEvent: (event) {
                  if (!mounted) return;
                  switch (event.kind) {
                    case BrowserEventKind.navigationStarted:
                      setState(() => _loading = true);
                    case BrowserEventKind.navigationCompleted:
                      setState(() => _loading = false);
                      unawaited(_read());
                    case BrowserEventKind.urlChanged ||
                        BrowserEventKind.loadError:
                      break;
                  }
                },
                onFailure: (_) {
                  if (mounted) setState(() => _failed = true);
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: FilledButton(
                onPressed: fresh.isEmpty ? null : () => unawaited(_add(fresh)),
                child: Text(
                  _games.isEmpty
                      ? t.no_games
                      : fresh.isEmpty
                      ? t.all_added
                      : t.add(n: fresh.length),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
