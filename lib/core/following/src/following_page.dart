// Dart imports:
import 'dart:async';

// Package imports:
import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../multi_search/widgets.dart';
import '../../my_lists/routes.dart';
import '../../search/local/types.dart';
import '../../search/local/widgets.dart';
import 'feed_kind.dart';
import 'followed_artists.dart';
import 'following_session.dart';
import 'following_settings.dart';
import 'following_sheet.dart';
import 'following_suggestions.dart';
import 'routes.dart';

/// New posts of the followed artists, or of the user's favorites.
class FollowingPage extends ConsumerStatefulWidget {
  const FollowingPage({this.kind = FeedKind.artists, super.key});

  final FeedKind kind;

  @override
  ConsumerState<FollowingPage> createState() => _FollowingPageState();
}

class _FollowingPageState extends ConsumerState<FollowingPage> {
  FollowingSession? _session;
  final _search = TextEditingController();

  /// Shows only this artist.
  String? _selected;

  /// Whether artists or sites changed while another page was on top.
  var _outdated = false;

  @override
  void initState() {
    super.initState();
    _session = _createSession();
    if (widget.kind == FeedKind.artists) {
      unawaited(ref.read(artistNameResolverProvider).resolve());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_outdated && (ModalRoute.isCurrentOf(context) ?? true)) {
      _outdated = false;
      WidgetsBinding.instance.addPostFrameCallback((_) => _restart());
    }
  }

  @override
  void dispose() {
    _session?.dispose();
    _search.dispose();
    super.dispose();
  }

  FollowingSession? _createSession() {
    final all = ref.read(feedMembersProvider(widget.kind));
    if (!all.any((e) => e.name == _selected)) _selected = null;
    final artists = [
      for (final artist in all)
        if (_selected == null || artist.name == _selected) artist,
    ];
    if (artists.isEmpty || ref.read(followingSitesProvider).isEmpty) {
      return null;
    }

    return createFollowingSession(
      ref,
      artists,
      kind: widget.kind,
      isWholeFeed: _selected == null,
      // Another artist or site doesn't end the search.
      matcher: _session?.matcher,
    );
  }

  void _restart() {
    if (!mounted) return;

    final old = _session;
    setState(() => _session = _createSession());
    // The old grid still listens to it during this frame.
    WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
  }

  /// Waits until the user is back, as they often change several at once.
  void _onChanged() {
    if (ModalRoute.isCurrentOf(context) ?? true) {
      _restart();
    } else {
      _outdated = true;
    }
  }

  /// Shows only an artist from the suggestions.
  void _pick(FollowedArtist artist) {
    final text = _search.text;
    _search.text = text.substring(0, text.lastIndexOf(RegExp(r'\s')) + 1);
    _session?.search(_search.text);
    _select(artist.name);
  }

  void _select(String? artist) {
    if (artist == _selected) return;
    _selected = artist;
    _restart();
  }

  @override
  Widget build(BuildContext context) {
    const names = ListEquality<String>();
    ref
      ..listen(
        // Names found in the meantime are used the next time.
        feedMembersProvider(widget.kind).select(
          (artists) => names.hash([for (final e in artists) e.name]),
        ),
        (_, _) => _onChanged(),
      )
      ..listen(followingSitesProvider, (previous, next) {
        final changed = !const SetEquality<int>().equals(
          previous?.map((e) => e.id).toSet(),
          next.map((e) => e.id).toSet(),
        );
        if (changed) _onChanged();
      });
    final t = context.t.following;
    final session = _session;
    final artists = ref.watch(feedMembersProvider(widget.kind));
    final isFavorites = widget.kind == FeedKind.favorites;

    return Scaffold(
      appBar: AppBar(
        title: Text(isFavorites ? t.favorites.title : t.title),
        actions: [
          if (!isFavorites)
            IconButton(
              tooltip: t.suggestions.title,
              onPressed: () => goToSuggestedArtistsPage(ref),
              icon: const KurumiIcon(KurumiIcons.star),
            ),
          IconButton(
            tooltip: context.t.multi_search.blacklists.title,
            onPressed: () => unawaited(showMultiSearchBlacklistSheet(context)),
            icon: const KurumiIcon(KurumiIcons.blacklist),
          ),
          IconButton(
            tooltip: isFavorites ? t.sites : t.manage,
            onPressed: () => unawaited(
              showFollowingSheet(context, kind: widget.kind),
            ),
            icon: const KurumiIcon(KurumiIcons.options),
          ),
        ],
      ),
      body: Column(
        children: [
          if (session != null)
            LocalSearchBar(
              controller: _search,
              hintText: isFavorites ? t.favorites.hint : t.search.hint,
              onSearch: () => _session?.search(_search.text),
              suggestionsBuilder: (context, close) => FollowingSuggestions(
                controller: _search,
                kind: widget.kind,
                artists: artists,
                posts: session.posts,
                onArtist: (artist) {
                  close();
                  _pick(artist);
                },
                onTag: (tag) {
                  _search.text = completeLastTag(_search.text, tag);
                  _session?.search(_search.text);
                },
              ),
            ),
          if (artists.length > 1)
            SizedBox(
              height: 48,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                itemCount: artists.length + 1,
                itemBuilder: (context, index) {
                  final artist = index == 0 ? null : artists[index - 1].name;

                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: FilterChip(
                      showCheckmark: false,
                      label: Text(
                        artist == null
                            ? (isFavorites ? t.favorites.all : t.everyone)
                            : ref.watch(
                                feedMemberNameProvider((widget.kind, artist)),
                              ),
                      ),
                      selected: _selected == artist,
                      onSelected: (_) => _select(artist),
                    ),
                  );
                },
              ),
            ),
          if (session != null) _SearchStatus(session: session),
          Expanded(
            child: session == null
                ? _Empty(
                    text: artists.isNotEmpty
                        ? t.no_sites
                        : isFavorites
                        ? t.favorites.empty
                        : t.empty,
                    action: artists.isNotEmpty
                        ? (isFavorites ? t.sites : t.manage)
                        : isFavorites
                        ? context.t.my_lists.title
                        : t.suggestions.title,
                    onPressed: () => artists.isNotEmpty
                        ? unawaited(
                            showFollowingSheet(context, kind: widget.kind),
                          )
                        : isFavorites
                        ? goToMyListsPage(ref)
                        : goToSuggestedArtistsPage(ref),
                  )
                : MultiSearchResults(
                    key: ObjectKey(session),
                    sites: session.sites,
                    posts: () => session.posts,
                    fetcher: session.fetch,
                    header: _Header(session: session),
                    reloads: session.reloads,
                    badgeBuilder: (context, post) =>
                        session.isNew(post) ? const _NewBadge() : null,
                  ),
          ),
        ],
      ),
    );
  }
}

/// Says how far the search got, as it only covers what is loaded.
class _SearchStatus extends StatelessWidget {
  const _SearchStatus({required this.session});

  final FollowingSession session;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: session.searchStatus,
    builder: (context, status, _) {
      if (status == null) return const SizedBox.shrink();
      final t = context.t.following.search;

      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
        child: Row(
          children: [
            Expanded(
              child: Text(
                t.status(found: status.found, loaded: status.loaded),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            if (status.ended && !status.searching)
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text(
                  t.end,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              )
            else
              TextButton(
                onPressed: status.searching ? null : session.searchFurther,
                child: Text(status.searching ? t.searching : t.load_more),
              ),
          ],
        ),
      );
    },
  );
}

class _Header extends StatelessWidget {
  const _Header({required this.session});

  final FollowingSession session;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([session.newCount, session.failedSites]),
    builder: (context, _) {
      final t = context.t;
      final theme = Theme.of(context);
      final count = session.newCount.value;
      final failed = session.failedSites.value;

      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (count > 0)
              Text(
                t.following.new_posts(n: count),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
            if (failed.isNotEmpty)
              Text(
                t.multi_search.failed_on(sites: failed.join(', ')),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
          ],
        ),
      );
    },
  );
}

class _NewBadge extends StatelessWidget {
  const _NewBadge();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.primary,
        borderRadius: const BorderRadius.all(Radius.circular(6)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Text(
          context.t.following.new_badge,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.bold,
            color: colors.onPrimary,
          ),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({
    required this.text,
    required this.action,
    required this.onPressed,
  });

  final String text;
  final String action;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 16,
        children: [
          Text(text, textAlign: TextAlign.center),
          FilledButton(onPressed: onPressed, child: Text(action)),
        ],
      ),
    ),
  );
}
