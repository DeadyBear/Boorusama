// Flutter imports:
import 'package:flutter/widgets.dart';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:path/path.dart' as p;

// Project imports:
import '../../../foundation/filesystem.dart';
import '../../../foundation/picker.dart';
import 'title_names.dart';

final _spaces = RegExp(r'\s+');

/// Where a space was forgotten between two tags, as in `-relife?-redline`.
final _glued = RegExp(r'(?<=[?!])-(?=[\p{L}\p{N}])', unicode: true);

/// Reads tags such as `-elden_ring -naruto`, or one per line. Empty if it's
/// something else, like a list of titles, whose words would be taken for tags.
List<String> parseTagList(String text) {
  final clean = text
      .replaceFirst('\uFEFF', '')
      .replaceAll('&#039;', "'")
      .replaceAll('&quot;', '"')
      .replaceAll('&amp;', '&')
      .trim();
  final excluded = clean.startsWith('-');
  if (!excluded && clean.split('\n').any((e) => e.trim().contains(_spaces))) {
    return const [];
  }

  return {
    for (final word in clean.split(_spaces))
      for (final tag in excluded ? word.split(_glued) : [word])
        if (normalizeTag(tag.startsWith('-') ? tag.substring(1) : tag)
            case final tag when tag.isNotEmpty)
          tag,
  }.toList();
}

/// Lets the user choose a file with tags. Null if there is nothing to import,
/// which the user is told about.
Future<({String name, List<String> tags})?> pickTagList(
  BuildContext context,
  WidgetRef ref,
) async {
  final t = context.t.my_lists;
  String? error;
  try {
    final path = await ref.read(appFilePickerProvider).pickFile();
    if (path == null) return null;

    final tags = parseTagList(
      await ref.read(appFileSystemProvider).readString(path),
    );
    if (tags.isNotEmpty) {
      return (name: p.basenameWithoutExtension(path), tags: tags);
    }
    error = t.no_tags;
  } catch (_) {
    error = t.unreadable;
  }
  if (context.mounted) Kurumi.showErrorToast(context, error);
  return null;
}
