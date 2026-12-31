// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../foundation/url_launcher.dart';
import '../../multi_search/routes.dart';
import '../../tags/tag/types.dart';
import 'favorite_widgets.dart';
import 'list_favorites.dart';
import 'my_lists.dart';
import 'routes.dart';
import 'title_matcher.dart';
import 'title_names.dart';

const _kTypingDelay = Duration(milliseconds: 500);
const _kMaxFound = 10;

Future<void> showTitleSheet(
  BuildContext context, {
  required int listId,
  required String titleKey,
}) => Kurumi.showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  builder: (_) => TitleSheet(listId: listId, titleKey: titleKey),
);

/// Changes the tags of a title.
class TitleSheet extends ConsumerStatefulWidget {
  const TitleSheet({required this.listId, required this.titleKey, super.key});

  final int listId;
  final String titleKey;

  @override
  ConsumerState<TitleSheet> createState() => _TitleSheetState();
}

class _TitleSheetState extends ConsumerState<TitleSheet> {
  final _text = TextEditingController();
  Timer? _typing;
  List<FoundTag>? _found;
  var _failed = false;

  @override
  void initState() {
    super.initState();
    final title = _title(ref.read(myListsProvider));
    if (title != null && (title.tags ?? const []).isEmpty) {
      _text.text = searchNamesOf(title.name).last;
      unawaited(_find());
    }
  }

  @override
  void dispose() {
    _typing?.cancel();
    _text.dispose();
    super.dispose();
  }

  ListTitle? _title(MyLists lists) => lists
      .byId(widget.listId)
      ?.counted
      .where((e) => e.key == widget.titleKey)
      .firstOrNull;

  void _onTyped(String _) {
    setState(() {});
    _typing?.cancel();
    _typing = Timer(_kTypingDelay, () => unawaited(_find()));
  }

  Future<void> _find() async {
    final text = _text.text.trim();
    final lookup = ref.read(tagLookupProvider);
    if (text.isEmpty || lookup == null) {
      if (mounted) setState(() => _found = null);
      return;
    }

    List<FoundTag>? found;
    try {
      found = await lookup(text);
    } catch (_) {
      // Tags can still be typed.
    }
    // The user went on typing.
    if (!mounted || text != _text.text.trim()) return;

    setState(() {
      _found = found;
      _failed = found == null;
    });
  }

  void _setTags(Iterable<String> tags) => unawaited(
    ref.read(myListsProvider.notifier).setTags(widget.titleKey, tags),
  );

  void _add(List<String> tags, Iterable<String> added) {
    _setTags([...tags, ...added]);
    _typing?.cancel();
    setState(() {
      _text.clear();
      _found = null;
      _failed = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t.my_lists;
    final theme = Theme.of(context);
    final title = _title(ref.watch(myListsProvider));
    if (title == null) return const SizedBox.shrink();

    final tags = title.tags ?? const <String>[];
    final favorite = tags.isEmpty
        ? null
        : ListFavorite(name: title.name, tag: tags.first);
    final typed = normalizeTag(_text.text);
    final found = (_found ?? const <FoundTag>[]).take(_kMaxFound);

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.85,
          ),
          child: Material(
            type: MaterialType.transparency,
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.symmetric(vertical: 16),
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 8,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              title.name,
                              style: theme.textTheme.titleLarge,
                            ),
                          ),
                          if (favorite != null)
                            FavoriteStarButton(
                              kind: FavoriteKind.titles,
                              favorite: favorite,
                            ),
                        ],
                      ),
                      if (favorite != null)
                        FilledButton.icon(
                          onPressed: () {
                            Navigator.of(context).pop();
                            goToTitleCharactersPage(ref, favorite);
                          },
                          icon: const KurumiIcon(KurumiIcons.person),
                          label: Text(t.characters.title),
                        ),
                      Text(
                        t.tags_description,
                        style: theme.textTheme.bodySmall,
                      ),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final tag in tags)
                            InputChip(
                              label: Text(tag.replaceAll('_', ' ')),
                              onDeleted: () =>
                                  _setTags(tags.where((e) => e != tag)),
                            ),
                        ],
                      ),
                      TextField(
                        controller: _text,
                        autocorrect: false,
                        onChanged: _onTyped,
                        decoration: InputDecoration(
                          hintText: t.find_tag,
                          errorText: _failed ? t.lookup_failed : null,
                          prefixIcon: const KurumiIcon(KurumiIcons.search),
                        ),
                      ),
                    ],
                  ),
                ),
                for (final tag in found)
                  ListTile(
                    title: Text(tag.name.replaceAll('_', ' ')),
                    subtitle: switch (tag.alias) {
                      final alias? => Text(alias.replaceAll('_', ' ')),
                      null => null,
                    },
                    trailing: Text('${tag.postCount}'),
                    onTap: () => _add(tags, [tag.name, ?tag.alias]),
                  ),
                if (typed.isNotEmpty && found.every((e) => e.name != typed))
                  ListTile(
                    leading: const KurumiIcon(KurumiIcons.add),
                    title: Text(t.add_typed(tag: typed)),
                    onTap: () => _add(tags, [typed]),
                  ),
                const Divider(),
                for (final (:service, :uri, :exact) in pagesOf(title))
                  ListTile(
                    leading: const KurumiIcon(KurumiIcons.openExternalArrow),
                    title: Text(
                      exact
                          ? t.open_on(service: service.title)
                          : t.find_on(service: service.title),
                    ),
                    onTap: () => unawaited(
                      launchExternalUrl(
                        uri,
                        launcher: ref.read(externalUrlLauncherProvider),
                      ),
                    ),
                  ),
                if (tags.isNotEmpty)
                  ListTile(
                    leading: const KurumiIcon(KurumiIcons.searchWeb),
                    title: Text(t.search),
                    onTap: () {
                      Navigator.of(context).pop();
                      goToMultiSearchPage(ref, query: tags.first);
                    },
                  ),
                // It would be back after the next update. The switch hides it.
                if (title.source == null)
                  ListTile(
                    leading: const KurumiIcon(KurumiIcons.delete),
                    title: Text(t.remove),
                    onTap: () {
                      Navigator.of(context).pop();
                      unawaited(
                        ref
                            .read(myListsProvider.notifier)
                            .removeTitle(widget.listId, widget.titleKey),
                      );
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
