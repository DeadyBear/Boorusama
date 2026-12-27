// Dart imports:
import 'dart:async';
import 'dart:convert';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:foundation/foundation.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../account_sync/routes.dart';
import '../../configs/config/types.dart';
import '../../posts/hidden/providers.dart';
import '../../posts/listing/providers.dart';
import '../../posts/listing/types.dart';
import '../../posts/listing/widgets.dart';
import '../../posts/post/providers.dart';
import '../../search/histories/providers.dart';
import '../../search/queries/providers.dart';
import '../../search/selected_tags/types.dart';
import '../../search/suggestions/providers.dart';
import '../../search/suggestions/widgets.dart';
import '../../settings/providers.dart';
import '../../tags/autocompletes/types.dart';
import '../../tags/metatag/types.dart';
import '../../tags/metatag/widgets.dart';
import 'multi_search_actions.dart';
import 'multi_search_blacklists.dart';
import 'multi_search_grid_item.dart';
import 'multi_search_landing.dart';
import 'multi_search_metatags.dart';
import 'multi_search_post.dart';
import 'multi_search_post_actions.dart';
import 'multi_search_query.dart';
import 'multi_search_session.dart';
import 'multi_search_site_chips.dart';
import 'multi_search_sites.dart';
import 'multi_search_translation_settings.dart';
import 'multi_search_translation_sheet.dart';

const _kSiteChangeDelay = Duration(milliseconds: 700);

class MultiSearchPage extends ConsumerStatefulWidget {
  const MultiSearchPage({super.key, this.initialQuery});

  final String? initialQuery;

  @override
  ConsumerState<MultiSearchPage> createState() => _MultiSearchPageState();
}

class _MultiSearchPageState extends ConsumerState<MultiSearchPage> {
  late final _text = TextEditingController(text: widget.initialQuery);
  final _focus = FocusNode();
  Timer? _siteChangeTimer;

  MultiSearchSession? _session;

  /// What the sites of [_session] were asked for.
  var _queries = const <SiteQuery>[];
  var _searched = '';

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onInputChanged);
    _text.addListener(_onInputChanged);
    if (widget.initialQuery != null) _session = _createSession();
  }

  @override
  void dispose() {
    _siteChangeTimer?.cancel();
    _text.dispose();
    _focus.dispose();
    _session?.dispose();
    super.dispose();
  }

  void _onInputChanged() {
    setState(() {});
    if (!_focus.hasFocus || _lastTag.isEmpty) return;

    final site = _suggestionSite;
    if (site == null) return;
    ref
        .read(suggestionsNotifierProvider(site.auth).notifier)
        .getSuggestions(_lastTag);
  }

  /// Tags are suggested by the first selected site.
  BooruConfig? get _suggestionSite =>
      ref.read(multiSearchSitesProvider).firstOrNull;

  String get _lastTag => switch (_text.text.lastIndexOf(' ')) {
    final i => _text.text.substring(i + 1),
  };

  String get _operator => switch (_lastTag) {
    final last when last.startsWith('-') || last.startsWith('~') => last[0],
    _ => '',
  };

  void _applySuggestion(AutocompleteData tag) =>
      _replaceLastTag('${tag.value.replaceAll(' ', '_')} ');

  /// Replaces the tag being typed, but not its operator.
  void _replaceLastTag(String tag) {
    final text = _text.text;
    final before = text.substring(0, text.length - _lastTag.length);
    _setText('$before$_operator$tag');
  }

  void _addTags(List<String> tags) {
    final text = _text.text.trimRight();
    _setText('${[if (text.isNotEmpty) text, ...tags].join(' ')} ');
  }

  void _startMetatag(String tag) {
    final prefix = metatagQueryText(tag);
    // A number is most often a minimum, and can still be edited.
    final isNumber = ref
        .read(multiSearchCatalogsProvider)
        .any((e) => e.catalog.readValue(prefix) is MetatagNumberInput);
    _replaceLastTag(isNumber ? '$prefix>=' : prefix);
    _focus.requestFocus();
  }

  void _setText(String next) {
    _text.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
  }

  MultiSearchSession? _createSession() {
    final sites = ref.read(multiSearchSitesProvider);
    if (sites.isEmpty) return null;

    final query = _text.text;
    _searched = query;
    _queries = translateForSites(
      (site) => ref.read(queryTranslatorProvider(site)),
      sites,
      query,
    );
    final queries = {for (final e in _queries) e.site.id: e.query};

    return MultiSearchSession(
      sites: sites,
      accepts: (site, post) => queries[site.id]!.accepts(post),
      fetcher: (site, page) => ref
          .read(postRepoProvider(site.search))
          .getPostsFromController(
            multiSearchTags(
              queries[site.id]!.tags.join(' '),
              ref.read(queryLanguageProvider(site.auth)),
            ),
            page,
          ),
    );
  }

  void _submit() {
    final tags = splitMultiSearchQuery(_text.text);
    if (tags.isNotEmpty) {
      unawaited(
        ref
            .read(searchHistoryProvider.notifier)
            .addHistory(
              tags.length == 1 ? tags.first : jsonEncode(tags),
              queryType: tags.length == 1 ? QueryType.simple : QueryType.list,
            ),
      );
    }
    _search();
  }

  void _search() {
    _siteChangeTimer?.cancel();
    _focus.unfocus();
    final old = _session;
    setState(() => _session = _createSession());
    // The old grid still listens to it during this frame.
    WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
  }

  void _showTranslation() {
    _focus.unfocus();
    unawaited(showTranslationSheet(context, query: _text.text));
  }

  void _onSitesChanged() {
    if (_session == null) return;

    _siteChangeTimer?.cancel();
    _siteChangeTimer = Timer(_kSiteChangeDelay, () {
      if (!mounted) return;
      if (ref.read(multiSearchSitesProvider).isEmpty) return;
      if (_text.text != _searched && _focus.hasFocus) return;
      _search();
    });
  }

  @override
  Widget build(BuildContext context) {
    ref
      ..listen(multiSearchSitesProvider, (_, _) => _onSitesChanged())
      ..listen(translationSettingsProvider, (_, _) => _onSitesChanged());
    final t = context.t.multi_search;
    final session = _session;
    final selected = ref.watch(multiSearchSitesProvider);
    final showSuggestions = _focus.hasFocus && _lastTag.isNotEmpty;
    final showLanding =
        !showSuggestions && (session == null || _focus.hasFocus);

    return PopScope(
      // Going back from the suggestions returns to the results.
      canPop: session == null || !_focus.hasFocus,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _focus.unfocus();
      },
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 0,
          title: TextField(
            controller: _text,
            focusNode: _focus,
            autofocus:
                widget.initialQuery == null &&
                ref.read(settingsProvider).autoFocusSearchBar,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              hintText: t.hint,
              border: InputBorder.none,
            ),
          ),
          actions: [
            if (_text.text.isNotEmpty)
              IconButton(
                tooltip: context.t.generic.action.clear,
                onPressed: _text.clear,
                icon: const KurumiIcon(KurumiIcons.close),
              ),
            IconButton(
              tooltip: context.t.settings.search.search,
              onPressed: selected.isEmpty ? null : _submit,
              icon: const KurumiIcon(KurumiIcons.search),
            ),
            IconButton(
              tooltip: context.t.account_sync.title,
              onPressed: () => goToSyncPage(ref),
              icon: const KurumiIcon(KurumiIcons.swap),
            ),
          ],
        ),
        body: Column(
          children: [
            MultiSearchSiteChips(
              session: session,
              onTranslationTap: _showTranslation,
            ),
            if (session != null && !showLanding && !showSuggestions)
              TranslationNote(queries: _queries, onTap: _showTranslation),
            Expanded(
              child: Stack(
                children: [
                  if (session != null)
                    _Results(key: ObjectKey(session), session: session),
                  if (showLanding)
                    Positioned.fill(
                      child: MultiSearchLanding(
                        notice: session != null && selected.isNotEmpty
                            ? null
                            : Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  4,
                                  16,
                                  12,
                                ),
                                child: Text(
                                  selected.isEmpty ? t.no_sites : t.intro,
                                ),
                              ),
                        onMetatagTap: _startMetatag,
                        onTagsAdded: _addTags,
                      ),
                    ),
                  if (showSuggestions)
                    Positioned.fill(
                      child: _Suggestions(
                        query: _lastTag,
                        site: selected.firstOrNull,
                        onSelected: _applySuggestion,
                        onValueChanged: _replaceLastTag,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Suggestions extends ConsumerWidget {
  const _Suggestions({
    required this.query,
    required this.site,
    required this.onSelected,
    required this.onValueChanged,
  });

  final String query;
  final BooruConfig? site;
  final ValueChanged<AutocompleteData> onSelected;

  /// Called with the value picked for the metatag being typed.
  final ValueChanged<String> onValueChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final site = this.site;
    if (site == null) return const SizedBox.shrink();

    final term = ref
        .watch(queryLanguageProvider(site.auth))
        .completion(query)
        .term;

    for (final (site: _, :catalog) in ref.watch(multiSearchCatalogsProvider)) {
      final input = catalog.readValue(term);
      if (input == null || !input.isPickable) continue;

      return ColoredBox(
        color: Theme.of(context).colorScheme.surface,
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(top: 4, bottom: 16),
          child: MetatagValuePanel(
            input: input,
            dateMetatag: catalog.dateMetatag,
            onChanged: onValueChanged,
            onCommitted: (tag) => onValueChanged('$tag '),
          ),
        ),
      );
    }

    final tags = ref
        .watch(suggestionsNotifierProvider(site.auth))
        .getSuggestionsFor(term);

    return TagSuggestionItems(
      config: site.auth,
      tags: tags ?? const IList.empty(),
      currentQuery: query,
      onItemTap: onSelected,
    );
  }
}

class _Results extends ConsumerWidget {
  const _Results({required this.session, super.key});

  final MultiSearchSession session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final actions = ref.watch(multiSearchActionsProvider);

    return PostScope<MultiSearchPost>(
      // Each site keeps its own page, so there is no page to jump to.
      pageMode: PageMode.infinite,
      fetcher: session.fetch,
      hiddenPostIdsFetcher: () => [
        for (final post in session.posts)
          if (actions.isHidden(post)) post.id,
      ],
      // An image counts as bookmarked if any site's copy is.
      bookmarkedUrlsResolver: (urls) => {
        for (final post in session.posts)
          if (post.copies.all.any(
            (copy) => urls.contains(copy.post.originalImageUrl),
          ))
            post.originalImageUrl,
      },
      blacklistedTagsFetcher: () =>
          ref.read(multiSearchBlacklistedTagsProvider.future),
      builder: (context, controller) => _HiddenPostsListener(
        session: session,
        controller: controller,
        child: PostGrid<MultiSearchPost>(
          controller: controller,
          multiSelectActions: MultiSearchSelectionActions(
            controller: controller,
          ),
          itemBuilder: (context, index, scrollController, _) =>
              MultiSearchGridItem(
                index: index,
                controller: controller,
                scrollController: scrollController,
              ),
        ),
      ),
    );
  }
}

class _HiddenPostsListener extends ConsumerWidget {
  const _HiddenPostsListener({
    required this.session,
    required this.controller,
    required this.child,
  });

  final MultiSearchSession session;
  final PostGridController<MultiSearchPost> controller;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sites = {for (final e in session.sites) e.auth.hiddenPostsSite};
    for (final site in sites) {
      ref.listen(hiddenPostsProvider(site), (_, _) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) unawaited(controller.refreshHiddenPosts());
        });
      });
    }
    ref.listen(multiSearchBlacklistedTagsProvider, (_, next) {
      if (next.isLoading) return;
      if (next.valueOrNull case final tags?) {
        unawaited(controller.setBlacklistedTags(tags));
      }
    });

    return child;
  }
}
