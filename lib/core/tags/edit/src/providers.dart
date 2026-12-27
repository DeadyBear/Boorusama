// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../../boorus/engine/providers.dart';
import '../../../configs/config/types.dart';
import 'tag_editor.dart';

/// Null for sites whose tags can't be edited from here.
final tagEditorProvider = Provider.family<TagEditor?, BooruConfigAuth>(
  (ref, config) => ref
      .watch(booruEngineRegistryProvider)
      .getRepository(config.booruType)
      ?.tagEditor(config),
);

/// Tags by site and post ID. Listed posts keep the tags they were loaded with,
/// so this holds the ones that were edited since.
final editedTagsProvider =
    NotifierProvider<EditedTagsNotifier, Map<(String, int), Set<String>>>(
      EditedTagsNotifier.new,
    );

class EditedTagsNotifier extends Notifier<Map<(String, int), Set<String>>> {
  @override
  Map<(String, int), Set<String>> build() => const {};

  void put(BooruConfigAuth config, int postId, Set<String> tags) =>
      state = {...state, (config.url, postId): tags};
}
