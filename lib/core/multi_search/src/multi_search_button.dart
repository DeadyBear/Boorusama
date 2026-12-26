// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../search/selected_tags/providers.dart';
import 'multi_search_query.dart';
import 'routes.dart';

/// Opens multi-search, with the picked [tags] if there are any.
class MultiSearchButton extends ConsumerWidget {
  const MultiSearchButton({super.key, this.tags});

  final SelectedTagController? tags;

  @override
  Widget build(BuildContext context, WidgetRef ref) => IconButton(
    splashRadius: 20,
    tooltip: context.t.multi_search.title,
    icon: const KurumiIcon(KurumiIcons.searchWeb),
    onPressed: () => goToMultiSearchPage(
      ref,
      query: switch (tags?.tagSet) {
        final tagSet? when tagSet.tags.isNotEmpty => toMultiSearchTags([
          for (final tag in tagSet.tags) tag.originalTag,
        ], tagSet.language).join(' '),
        _ => null,
      },
    ),
  );
}
