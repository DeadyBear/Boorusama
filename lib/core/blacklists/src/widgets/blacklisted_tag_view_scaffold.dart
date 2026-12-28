// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../../foundation/clipboard.dart';
import '../../../../foundation/html.dart';
import '../../../widgets/widgets.dart';
import '../routes/local_routes.dart';
import '../types/utils.dart';
import 'blacklisted_tag_list.dart';
import 'blacklisted_tag_search_bar.dart';

class BlacklistedTagsViewScaffold extends ConsumerStatefulWidget {
  const BlacklistedTagsViewScaffold({
    required this.tags,
    required this.onRemoveTag,
    required this.onEditTap,
    required this.onAddTag,
    required this.title,
    required this.actions,
    required this.limitation,
    super.key,
  });

  final String title;
  final List<Widget> actions;
  final List<String>? tags;
  final void Function(String tag) onRemoveTag;
  final void Function(String oldTag, String newTag) onEditTap;
  final void Function(String tag) onAddTag;
  final Widget limitation;

  @override
  ConsumerState<BlacklistedTagsViewScaffold> createState() =>
      _BlacklistedTagsViewScaffoldState();
}

class _BlacklistedTagsViewScaffoldState
    extends ConsumerState<BlacklistedTagsViewScaffold> {
  final _searchController = TextEditingController();
  List<String>? _filteredTags;

  @override
  void initState() {
    super.initState();
    _filteredTags = widget.tags;
  }

  @override
  void didUpdateWidget(BlacklistedTagsViewScaffold oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.tags != oldWidget.tags) {
      _filterTags();
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _filterTags() {
    final query = _searchController.text.trim().toLowerCase();
    if (query.isEmpty) {
      setState(() {
        _filteredTags = widget.tags;
      });
      return;
    }

    setState(() {
      _filteredTags = widget.tags
          ?.where((tag) => tag.toLowerCase().contains(query))
          .toList();
    });
  }

  /// Copies the listed tags, one per line, which is how sites take them.
  void _copyAll(List<String> tags) => unawaited(
    AppClipboard.copyAndToast(
      context,
      tags.join('\n'),
      message: context.t.blacklisted_tags.copied(n: tags.length),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final tags = _filteredTags ?? const <String>[];

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          if (tags.isNotEmpty)
            IconButton(
              tooltip: context.t.blacklisted_tags.copy_all,
              onPressed: () => _copyAll(tags),
              icon: const KurumiIcon(KurumiIcons.copy),
            ),
          IconButton(
            onPressed: () {
              goToBlacklistedTagsSearchPage(
                context,
                onSelectDone: (tagItems, currentQuery) {
                  final tagString = joinBlackTagItems(tagItems, currentQuery);

                  widget.onAddTag(tagString);
                },
              );
            },
            icon: const KurumiIcon(KurumiIcons.add),
          ),
          ...widget.actions,
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: 600,
            ),
            child: Column(
              children: [
                BlacklistedTagSearchBar(
                  controller: _searchController,
                  onSearch: _filterTags,
                ),
                Expanded(
                  child: BlacklistedTagList(
                    tags: _filteredTags,
                    onRemoveTag: widget.onRemoveTag,
                    onEditTap: widget.onEditTap,
                    limitation: widget.limitation,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class DefaultBlacklistTagsLimitation extends ConsumerWidget {
  const DefaultBlacklistTagsLimitation({
    super.key,
    required this.storageKey,
  });

  final String storageKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Kurumi.themeOf(context).colorScheme;

    return PersistentDismissalWrapper(
      storageKey: storageKey,
      child: KurumiWarningContainer(
        title: 'Limitation'.hc,
        contentBuilder: (context) => AppHtml(
          data: context.t.blacklisted_tags.limitation_notice,
        ),
        actions: [
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: colorScheme.onSurface,
            ),
            onPressed: () async {
              await dismissPersistently(ref, storageKey);
            },
            child: Text(
              context.t.reminder.dont_show_again,
            ),
          ),
        ],
      ),
    );
  }
}
