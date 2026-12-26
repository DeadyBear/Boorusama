// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../foundation/url_launcher.dart';
import 'saucenao.dart';

Future<void> showSauceNaoKeyDialog(BuildContext context) => showDialog(
  context: context,
  routeSettings: const RouteSettings(name: 'saucenao_key'),
  builder: (_) => const _SauceNaoKeyDialog(),
);

class _SauceNaoKeyDialog extends ConsumerStatefulWidget {
  const _SauceNaoKeyDialog();

  @override
  ConsumerState<_SauceNaoKeyDialog> createState() => _SauceNaoKeyDialogState();
}

class _SauceNaoKeyDialogState extends ConsumerState<_SauceNaoKeyDialog> {
  late final _controller = TextEditingController(
    text: ref.read(sauceNaoKeyProvider),
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t.image_search;

    return AlertDialog(
      title: Text(t.key_title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            Text(t.key_description),
            TextField(
              controller: _controller,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(labelText: t.key_label),
            ),
            TextButton(
              onPressed: () => unawaited(
                launchExternalUrlString(
                  kSauceNaoKeyUrl,
                  launcher: ref.read(externalUrlLauncherProvider),
                ),
              ),
              child: Text(t.get_key),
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
          onPressed: () {
            unawaited(
              ref.read(sauceNaoKeyProvider.notifier).save(_controller.text),
            );
            Navigator.of(context).pop();
          },
          child: Text(context.t.generic.action.save),
        ),
      ],
    );
  }
}
