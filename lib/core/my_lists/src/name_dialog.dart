// Package imports:
import 'package:i18n/i18n.dart';
import 'package:kurumi/material.dart';

/// Asks for the name of a list. Null if it was cancelled.
Future<String?> showListNameDialog(
  BuildContext context, {
  required String title,
  required String action,
  String initialName = '',
  String? description,
}) => showDialog<String>(
  context: context,
  builder: (_) => _NameDialog(
    title: title,
    action: action,
    initialName: initialName,
    description: description,
  ),
);

class _NameDialog extends StatefulWidget {
  const _NameDialog({
    required this.title,
    required this.action,
    required this.initialName,
    required this.description,
  });

  final String title;
  final String action;
  final String initialName;
  final String? description;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _text = TextEditingController(text: widget.initialName);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _text.text.trim();
    if (name.isNotEmpty) Navigator.of(context).pop(name);
  }

  Widget _buildField(BuildContext context) => TextField(
    controller: _text,
    // The description is easier to read without the keyboard.
    autofocus: widget.description == null,
    textCapitalization: TextCapitalization.sentences,
    onSubmitted: (_) => _submit(),
    decoration: InputDecoration(
      labelText: context.t.my_lists.name,
      hintText: context.t.my_lists.name_hint,
    ),
  );

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          if (widget.description case final description?) Text(description),
          _buildField(context),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(context.t.generic.action.cancel),
      ),
      ValueListenableBuilder(
        valueListenable: _text,
        builder: (context, value, _) => FilledButton(
          onPressed: value.text.trim().isEmpty ? null : _submit,
          child: Text(widget.action),
        ),
      ),
    ],
  );
}
