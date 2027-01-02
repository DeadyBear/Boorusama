// Package imports:
import 'package:i18n/i18n.dart';
import 'package:kurumi/material.dart';

// Project imports:
import 'picture_settings.dart';

/// Asks for the query of a single title or character. Null if it was cancelled,
/// and without a query to go back to the settings for every picture.
Future<({String? query})?> showTagQueryDialog(
  BuildContext context, {
  required String tag,
  required String initialQuery,
  required bool canReset,
}) => showDialog<({String? query})>(
  context: context,
  builder: (_) => _TagQueryDialog(
    tag: tag,
    initialQuery: initialQuery,
    canReset: canReset,
  ),
);

class _TagQueryDialog extends StatefulWidget {
  const _TagQueryDialog({
    required this.tag,
    required this.initialQuery,
    required this.canReset,
  });

  final String tag;
  final String initialQuery;
  final bool canReset;

  @override
  State<_TagQueryDialog> createState() => _TagQueryDialogState();
}

class _TagQueryDialogState extends State<_TagQueryDialog> {
  late final _text = TextEditingController(text: widget.initialQuery);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _close(String? query) => Navigator.of(context).pop((query: query));

  @override
  Widget build(BuildContext context) {
    final t = context.t.my_lists.pictures;

    return AlertDialog(
      title: Text(t.tag_query_title(name: widget.tag.replaceAll('_', ' '))),
      content: SingleChildScrollView(
        child: ValueListenableBuilder(
          valueListenable: _text,
          builder: (context, value, _) => TextField(
            controller: _text,
            autofocus: true,
            autocorrect: false,
            enableSuggestions: false,
            maxLines: null,
            keyboardType: TextInputType.text,
            onSubmitted: (value) => _close(value.trim()),
            decoration: InputDecoration(
              labelText: t.query,
              helperText: t.query_help(
                tag: kPictureTag,
                example: PictureSettings(
                  query: value.text,
                ).queryFor(widget.tag),
              ),
              helperMaxLines: 6,
            ),
          ),
        ),
      ),
      actions: [
        if (widget.canReset)
          TextButton(
            onPressed: () => _close(null),
            child: Text(t.tag_query_reset),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.t.generic.action.cancel),
        ),
        FilledButton(
          onPressed: () => _close(_text.text.trim()),
          child: Text(context.t.generic.action.save),
        ),
      ],
    );
  }
}
