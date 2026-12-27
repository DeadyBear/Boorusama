// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../config_widgets/website_logo.dart';
import '../../configs/config/types.dart';
import '../../configs/manage/providers.dart';
import '../../search/search/routes.dart';
import 'multi_search_sites.dart';
import 'multi_search_translation.dart';
import 'multi_search_translation_settings.dart';

Future<void> showTranslationSheet(
  BuildContext context, {
  required String query,
}) => Kurumi.showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  builder: (_) => TranslationSheet(query: query),
);

/// Shows what each site is asked for, and the tags the user matched.
class TranslationSheet extends ConsumerWidget {
  const TranslationSheet({required this.query, super.key});

  final String query;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.multi_search.translation;
    final theme = Theme.of(context);
    final settings = ref.watch(translationSettingsProvider);
    final notifier = ref.watch(translationSettingsProvider.notifier);
    final queries = translateForSites(
      (site) => ref.watch(queryTranslatorProvider(site)),
      ref.watch(multiSearchSitesProvider),
      query,
    );

    return _Sheet(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(t.title, style: theme.textTheme.titleLarge),
        ),
        SwitchListTile(
          title: Text(t.enable),
          subtitle: Text(t.description),
          value: settings.enabled,
          onChanged: (value) => unawaited(notifier.setEnabled(enabled: value)),
        ),
        if (query.trim().isNotEmpty) ...[
          _Header(t.sent),
          for (final (:site, :query, changed: _) in queries)
            ListTile(
              dense: true,
              leading: ConfigAwareWebsiteLogo.fromConfig(site.auth),
              title: Text(site.name),
              subtitle: Text(
                [
                  if (query.tags.isEmpty)
                    t.no_filters
                  else
                    query.tags.join(' '),
                  if (query.skipped.isNotEmpty)
                    t.left_out(tags: query.skipped.join(' ')),
                ].join('\n'),
              ),
            ),
        ],
        _Header(t.tag_names),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: Text(
            t.tag_names_description,
            style: theme.textTheme.bodySmall,
          ),
        ),
        for (final names in settings.tagNames)
          ListTile(
            title: Text(names.values.toSet().join(' = ')),
            subtitle: Text(names.keys.join(', ')),
            onTap: () => unawaited(_edit(context, names)),
            trailing: IconButton(
              tooltip: context.t.generic.action.delete,
              onPressed: () => unawaited(notifier.removeNames(names)),
              icon: const KurumiIcon(KurumiIcons.delete),
            ),
          ),
        ListTile(
          leading: const KurumiIcon(KurumiIcons.add),
          title: Text(t.add),
          onTap: () => unawaited(_edit(context, null)),
        ),
      ],
    );
  }

  Future<void> _edit(BuildContext context, TagNames? names) =>
      Kurumi.showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => TagNamesEditor(names: names),
      );
}

/// Picks the name of one tag on each site.
class TagNamesEditor extends ConsumerStatefulWidget {
  const TagNamesEditor({super.key, this.names});

  final TagNames? names;

  @override
  ConsumerState<TagNamesEditor> createState() => _TagNamesEditorState();
}

class _TagNamesEditorState extends ConsumerState<TagNamesEditor> {
  late final _names = {...?widget.names};

  void _pick(BooruConfig site) {
    void select(String tag) {
      final name = tag.trim().toLowerCase().replaceAll(' ', '_');
      if (name.isEmpty || !mounted) return;
      setState(() => _names[site.tagNamesKey] = name);
    }

    goToQuickSearchPage(
      context,
      ref: ref,
      initialConfig: site.auth,
      showInputSelector: false,
      onSelected: (tag, _) => select(tag),
      onSubmitted: (context, text, _) {
        Navigator.of(context).pop();
        select(text);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t.multi_search.translation;
    final theme = Theme.of(context);
    final sites = {
      for (final site in ref.watch(booruConfigProvider).toList().reversed)
        site.tagNamesKey: site,
    }.values.toList().reversed;

    return _Sheet(
      footer: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: FilledButton(
          onPressed: _names.length > 1
              ? () {
                  unawaited(
                    ref.read(translationSettingsProvider.notifier).saveNames({
                      ..._names,
                    }, old: widget.names),
                  );
                  Navigator.of(context).pop();
                }
              : null,
          child: Text(context.t.generic.action.save),
        ),
      ),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(t.tag_names, style: theme.textTheme.titleLarge),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Text(t.pick_two, style: theme.textTheme.bodySmall),
        ),
        for (final site in sites)
          ListTile(
            leading: ConfigAwareWebsiteLogo.fromConfig(site.auth),
            title: Text(site.name),
            subtitle: Text(_names[site.tagNamesKey] ?? t.pick),
            onTap: () => _pick(site),
            trailing: _names.containsKey(site.tagNamesKey)
                ? IconButton(
                    tooltip: context.t.generic.action.clear,
                    onPressed: () =>
                        setState(() => _names.remove(site.tagNamesKey)),
                    icon: const KurumiIcon(KurumiIcons.close),
                  )
                : null,
          ),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
    child: Text(text, style: Theme.of(context).textTheme.titleSmall),
  );
}

class _Sheet extends StatelessWidget {
  const _Sheet({required this.children, this.footer});

  final List<Widget> children;
  final Widget? footer;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.85,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(vertical: 16),
                children: children,
              ),
            ),
            ?footer,
          ],
        ),
      ),
    ),
  );
}

/// Says that some sites got a different search than what was typed.
class TranslationNote extends StatelessWidget {
  const TranslationNote({
    required this.queries,
    required this.onTap,
    super.key,
  });

  final List<SiteQuery> queries;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.t.multi_search.translation;
    final theme = Theme.of(context);
    final sites = [
      for (final e in queries)
        if (e.changed) e.site.name,
    ];
    if (sites.isEmpty) return const SizedBox.shrink();

    final skipped = queries.any((e) => e.query.skipped.isNotEmpty);
    final color = theme.colorScheme.primary;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          spacing: 8,
          children: [
            KurumiIcon(KurumiIcons.translate, size: 16, color: color),
            Expanded(
              child: Text(
                [
                  t.translated(sites: sites.join(', ')),
                  if (skipped) t.some_left_out,
                ].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(color: color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
