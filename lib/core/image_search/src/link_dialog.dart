// Dart imports:
import 'dart:async';

// Package imports:
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../foundation/clipboard.dart';
import 'linked_media.dart';

/// Asks for a link to search with, starting with a copied one.
Future<Uri?> showImageLinkDialog(BuildContext context) => showDialog<Uri>(
  context: context,
  builder: (_) => const ImageLinkDialog(),
);

class ImageLinkDialog extends StatefulWidget {
  const ImageLinkDialog({super.key});

  @override
  State<ImageLinkDialog> createState() => _ImageLinkDialogState();
}

class _ImageLinkDialogState extends State<ImageLinkDialog> {
  final _text = TextEditingController();
  var _invalid = false;

  @override
  void initState() {
    super.initState();
    unawaited(_paste(onlyLinks: true));
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _paste({bool onlyLinks = false}) async {
    final copied = await AppClipboard.paste('text/plain');
    if (!mounted || copied == null) return;

    final link = findLink(copied)?.toString();
    if (onlyLinks && (link == null || _text.text.isNotEmpty)) return;

    final text = link ?? copied.trim();
    setState(() => _invalid = false);
    _text.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  void _submit() {
    final link = readTypedLink(_text.text);
    if (link == null) {
      setState(() => _invalid = true);
      return;
    }
    Navigator.of(context).pop(link);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t.image_search;

    return AlertDialog(
      title: Text(t.paste_link),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 16,
          children: [
            Text(t.link_description),
            TextField(
              controller: _text,
              autofocus: true,
              autocorrect: false,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                hintText: 'https://',
                errorText: _invalid ? t.not_a_link : null,
                suffixIcon: IconButton(
                  tooltip: MaterialLocalizations.of(context).pasteButtonLabel,
                  onPressed: () => unawaited(_paste()),
                  icon: const KurumiIcon(KurumiIcons.paste),
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.t.generic.action.cancel),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(context.t.settings.search.search),
        ),
      ],
    );
  }
}
