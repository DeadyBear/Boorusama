// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../foundation/filesystem.dart';
import '../../../foundation/picker.dart';
import 'title_names.dart';

/// Asks for titles to add. Null if it was cancelled.
Future<List<String>?> showAddTitlesSheet(BuildContext context) =>
    Kurumi.showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const AddTitlesSheet(),
    );

class AddTitlesSheet extends ConsumerStatefulWidget {
  const AddTitlesSheet({super.key});

  @override
  ConsumerState<AddTitlesSheet> createState() => _AddTitlesSheetState();
}

class _AddTitlesSheetState extends ConsumerState<AddTitlesSheet> {
  final _text = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _pick() => pickSingleFilePathToastOnError(
    context: context,
    picker: ref.read(appFilePickerProvider),
    onPick: (path) => unawaited(_read(path)),
  );

  /// Shows the titles first, so the user can leave some out.
  Future<void> _read(String path) async {
    final t = context.t.my_lists;
    String? error;
    var titles = const <String>[];
    try {
      titles = parseTitles(
        await ref.read(appFileSystemProvider).readString(path),
      );
      if (titles.isEmpty) error = t.no_titles;
    } catch (_) {
      error = t.unreadable;
    }
    if (!mounted) return;

    setState(() => _error = error);
    if (titles.isEmpty) return;
    _text.text = [
      if (_text.text.trim().isNotEmpty) _text.text.trim(),
      ...titles,
    ].join('\n');
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t.my_lists;
    final theme = Theme.of(context);

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          MediaQuery.viewInsetsOf(context).bottom + 16,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Text(t.add, style: theme.textTheme.titleLarge),
            Text(t.add_description, style: theme.textTheme.bodySmall),
            Flexible(
              child: TextField(
                controller: _text,
                autofocus: true,
                minLines: 4,
                maxLines: 10,
                keyboardType: TextInputType.multiline,
                decoration: InputDecoration(
                  hintText: t.add_hint,
                  errorText: _error,
                ),
              ),
            ),
            OverflowBar(
              alignment: MainAxisAlignment.spaceBetween,
              overflowAlignment: OverflowBarAlignment.end,
              children: [
                TextButton.icon(
                  onPressed: () => unawaited(_pick()),
                  icon: const KurumiIcon(KurumiIcons.document),
                  label: Text(t.choose_file),
                ),
                ValueListenableBuilder(
                  valueListenable: _text,
                  builder: (context, value, _) {
                    final titles = parseTitles(value.text);

                    return FilledButton(
                      onPressed: titles.isEmpty
                          ? null
                          : () => Navigator.of(context).pop(titles),
                      child: Text(t.add),
                    );
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
