// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../../foundation/url_launcher.dart';
import '../../../bookmarks/providers.dart';
import '../../../configs/config/types.dart';
import '../../../posts/post/providers.dart';
import '../../../posts/post/types.dart';
import '../../../search/suggestions/providers.dart';
import '../../../search/suggestions/widgets.dart';
import '../../show/providers.dart';
import '../../tag/providers.dart';
import '../../tag/types.dart';
import 'providers.dart';
import 'tag_edit_browser_page.dart';
import 'tag_editor.dart';

/// Edits the tags of a post on its site.
class TagEditPage extends ConsumerStatefulWidget {
  const TagEditPage({required this.config, required this.post, super.key});

  final BooruConfigAuth config;
  final Post post;

  @override
  ConsumerState<TagEditPage> createState() => _TagEditPageState();
}

class _TagEditPageState extends ConsumerState<TagEditPage> {
  final _input = TextEditingController();
  final _focus = FocusNode();

  /// The tags on the site, null while they load.
  Set<String>? _tags;
  Object? _error;
  final _added = <String>{};
  final _removed = <String>{};
  var _saving = false;
  var _done = false;

  bool get _hasChanges => _added.isNotEmpty || _removed.isNotEmpty;

  /// The word being typed.
  String get _query => _input.text.split(RegExp(r'\s')).last.toLowerCase();

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _error = null;
      _tags = null;
    });
    try {
      final editor = ref.read(tagEditorProvider(widget.config));
      if (editor == null) {
        throw const TagEditException(TagEditProblem.notEditable);
      }
      final tags = await editor.load(widget.post.id);
      if (mounted) setState(() => _tags = tags);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _add(String text) {
    final tags = _tags;
    if (tags == null || _saving) return;

    setState(() {
      for (final tag in parseTypedTags(text)) {
        _removed.remove(tag);
        if (!tags.contains(tag)) _added.add(tag);
      }
      _input.clear();
    });
    _focus.requestFocus();
  }

  void _pick(String tag) {
    // Keeps the words in front of the one that was completed.
    final text = _input.text;
    _add('${text.substring(0, text.length - _query.length)} $tag');
  }

  void _toggle(String tag) {
    if (_saving) return;

    setState(() {
      if (_added.remove(tag)) return;
      if (!_removed.remove(tag)) _removed.add(tag);
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    // What is still in the field was meant to be added too.
    if (_input.text.trim().isNotEmpty) _add(_input.text);

    final editor = ref.read(tagEditorProvider(widget.config));
    final tags = _tags;
    if (editor == null || tags == null || !_hasChanges) return;

    final t = context.t.tag_edit;
    if (_added.isEmpty && _removed.length == tags.length) {
      Kurumi.showErrorToast(context, t.needs_tags);
      return;
    }

    _focus.unfocus();
    setState(() => _saving = true);
    try {
      final saved = await editor.save(
        widget.post.id,
        added: {..._added},
        removed: {..._removed},
      );
      if (!mounted) return;

      _finish(saved);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      switch (e) {
        case TagEditException(problem: TagEditProblem.needsCaptcha):
          await _saveOnSite(editor);
        // Not every captcha can be told from the form.
        case TagEditException(problem: TagEditProblem.notSaved):
          if (await _offerSite() && mounted) await _saveOnSite(editor);
        default:
          Kurumi.showErrorToast(context, _describe(e, saving: true));
      }
    }
  }

  Future<bool> _offerSite() async {
    final t = context.t.tag_edit;
    final site = siteHostOf(widget.config.url);

    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            content: Text(t.not_saved(site: site)),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: Text(t.keep_editing),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: Text(t.finish_on(site: site)),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _saveOnSite(TagEditor editor) async {
    final saved = await Navigator.of(context).push<Set<String>>(
      MaterialPageRoute(
        builder: (_) => TagEditBrowserPage(
          editor: editor,
          postId: widget.post.id,
          site: siteHostOf(widget.config.url),
          added: {..._added},
          removed: {..._removed},
        ),
      ),
    );
    if (mounted && saved != null) _finish(saved);
  }

  void _finish(Set<String> saved) {
    final params = (widget.config, widget.post);
    ref
        .read(editedTagsProvider.notifier)
        .put(
          widget.config,
          widget.post.id,
          saved,
        );
    ref
      ..invalidate(tagGroupsProvider(params))
      ..invalidate(showTagsProvider(params))
      ..invalidate(
        artistCharacterGroupProvider((
          post: widget.post,
          auth: widget.config,
        )),
      );
    Kurumi.showSuccessToast(context, context.t.tag_edit.saved);
    setState(() => _done = true);
    // The page can only be left once that is built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  String _describe(Object error, {bool saving = false}) {
    final t = context.t.tag_edit;
    final site = siteHostOf(widget.config.url);

    return switch (error) {
      TagEditException(problem: TagEditProblem.notSignedIn) => t.not_signed_in(
        site: site,
      ),
      TagEditException(problem: TagEditProblem.notEditable) => t.not_editable(
        site: site,
      ),
      TagEditException(problem: TagEditProblem.notSaved) => t.not_saved(
        site: site,
      ),
      _ => saving ? t.save_failed(site: site) : t.load_failed(site: site),
    };
  }

  Future<void> _confirmLeave() async {
    final t = context.t.tag_edit;
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(t.discard_title),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(t.keep_editing),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(t.discard),
          ),
        ],
      ),
    );
    if (!mounted || !(leave ?? false)) return;

    setState(() => _done = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t.tag_edit;
    final tags = _tags;

    return PopScope(
      canPop: _done || (!_saving && !_hasChanges),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_saving) unawaited(_confirmLeave());
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(t.title(site: siteHostOf(widget.config.url))),
          actions: [
            if (tags != null)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: _saving
                    ? const Padding(
                        padding: EdgeInsets.all(12),
                        child: SizedBox.square(
                          dimension: 24,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : TextButton(
                        onPressed: _hasChanges ? _save : null,
                        child: Text(
                          _hasChanges
                              ? t.save_changes(
                                  added: _added.length,
                                  removed: _removed.length,
                                )
                              : t.save,
                        ),
                      ),
              ),
          ],
        ),
        body: SafeArea(
          child: switch ((_error, tags)) {
            (final error?, _) => _LoadError(
              message: _describe(error),
              onRetry: () => unawaited(_load()),
              onOpenSite: _openSite,
            ),
            (_, final tags?) => _buildEditor(context, tags),
            _ => const Center(child: CircularProgressIndicator()),
          },
        ),
      ),
    );
  }

  void _openSite() => unawaited(
    launchExternalUrlString(
      ref.read(postLinkGeneratorProvider(widget.config)).getLink(widget.post),
      launcher: ref.read(externalUrlLauncherProvider),
    ),
  );

  Widget _buildEditor(BuildContext context, Set<String> tags) {
    final t = context.t.tag_edit;
    final theme = Theme.of(context);
    final categories = {
      for (final tag
          in ref
                  .watch(showTagsProvider((widget.config, widget.post)))
                  .valueOrNull ??
              const <Tag>[])
        tag.rawName: tag.category.name,
    };

    Widget chip(String tag) {
      final isAdded = _added.contains(tag);
      final isRemoved = _removed.contains(tag);
      final color = switch (categories[tag]) {
        final category? => ref.watch(
          tagColorProvider((widget.config, category)),
        ),
        null => null,
      };

      return InputChip(
        key: ValueKey(tag),
        avatar: isAdded ? const KurumiIcon(KurumiIcons.add, size: 16) : null,
        label: Text(
          tag.replaceAll('_', ' '),
          style: TextStyle(
            color: isRemoved ? theme.colorScheme.outline : color,
            decoration: isRemoved ? TextDecoration.lineThrough : null,
          ),
        ),
        side: isAdded ? BorderSide(color: theme.colorScheme.primary) : null,
        deleteIcon: KurumiIcon(
          isRemoved ? KurumiIcons.refresh : KurumiIcons.close,
          size: 16,
        ),
        deleteButtonTooltipMessage: isRemoved ? t.restore : t.remove,
        onDeleted: _saving ? null : () => _toggle(tag),
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: KurumiTextField(
            controller: _input,
            focusNode: _focus,
            enabled: !_saving,
            autocorrect: false,
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(hintText: t.hint),
            onChanged: (_) {
              setState(() {});
              if (_query.isNotEmpty) {
                ref
                    .read(suggestionsNotifierProvider(widget.config).notifier)
                    .getSuggestions(_query);
              }
            },
            onSubmitted: _add,
          ),
        ),
        Expanded(
          child: _query.isNotEmpty
              ? Column(
                  children: [
                    ListTile(
                      leading: const KurumiIcon(KurumiIcons.add),
                      title: Text(t.add(tag: _query)),
                      onTap: () => _add(_input.text),
                    ),
                    Expanded(
                      child: TagSuggestionItems(
                        config: widget.config,
                        tags: ref.watch(
                          suggestionProvider((widget.config, _query)),
                        ),
                        currentQuery: _query,
                        onItemTap: (tag) => _pick(tag.value),
                      ),
                    ),
                  ],
                )
              : SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        t.public_note(site: siteHostOf(widget.config.url)),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.hintColor,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final tag in _added) chip(tag),
                          for (final tag in tags) chip(tag),
                        ],
                      ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({
    required this.message,
    required this.onRetry,
    required this.onOpenSite,
  });

  final String message;
  final VoidCallback onRetry;
  final VoidCallback onOpenSite;

  @override
  Widget build(BuildContext context) {
    final t = context.t.tag_edit;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton(onPressed: onRetry, child: Text(t.retry)),
            TextButton(onPressed: onOpenSite, child: Text(t.open_site)),
          ],
        ),
      ),
    );
  }
}
