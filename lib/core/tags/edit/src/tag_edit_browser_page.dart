// Dart imports:
import 'dart:async';
import 'dart:convert';

// Flutter imports:
import 'package:flutter/foundation.dart';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../../foundation/browser/providers.dart';
import '../../../../foundation/browser/types.dart';
import '../../../widgets/embedded_browser_host.dart';
import 'tag_editor.dart';

enum _Status { opening, noForm, filled, checking, notSaved, failed }

/// Shows the site's own edit form with the tags filled in, for a person to
/// solve its captcha and send it. Pops with the saved tags.
class TagEditBrowserPage extends ConsumerStatefulWidget {
  const TagEditBrowserPage({
    required this.editor,
    required this.postId,
    required this.site,
    required this.added,
    required this.removed,
    super.key,
  });

  final TagEditor editor;
  final int postId;
  final String site;

  final Set<String> added;
  final Set<String> removed;

  @override
  ConsumerState<TagEditBrowserPage> createState() => _TagEditBrowserPageState();
}

class _TagEditBrowserPageState extends ConsumerState<TagEditBrowserPage> {
  late final Uri _formUri = widget.editor.formUri(widget.postId);

  /// The tags from just before the edit, so that nobody else's edits are taken
  /// for this one. Null if they couldn't be loaded.
  late final Future<Set<String>?> _before = widget.editor
      .load(widget.postId)
      .then<Set<String>?>((tags) => tags)
      .catchError((_) => null);
  EmbeddedBrowserSession? _session;
  var _status = _Status.opening;

  /// Whether the filled form was shown, so the next page can be its answer.
  var _shown = false;
  var _busy = false;

  /// Whether another page was opened since. Browsers can report the same page
  /// more than once.
  var _left = false;

  @override
  void initState() {
    super.initState();
    unawaited(_before);
  }

  Future<void> _onPageLoaded() async {
    if (_busy) return;
    if (_shown) {
      if (!_left) return;
      _left = false;
      if (await _check()) return;
    }
    await _fill();
  }

  Future<void> _fill() async {
    final session = _session;
    if (session == null || !mounted) return;

    var filled = false;
    try {
      // The page may have moved on to another site.
      final uri = await session.currentUri();
      if (uri?.origin == _formUri.origin) {
        final result = await session.evaluateJavaScript(
          fillTagFormScript(added: widget.added, removed: widget.removed),
        );
        filled = '$result'.contains('1');
      }
    } catch (_) {
      // The page was closed or replaced, another event follows.
    }
    if (!mounted) return;

    setState(() {
      final retry = _shown;
      if (filled) _left = false;
      _shown |= filled;
      _status = switch ((filled, retry)) {
        (true, true) => _Status.notSaved,
        (true, false) => _Status.filled,
        (false, _) => _Status.noForm,
      };
    });
  }

  /// Whether the tags changed on the site. Closes the page if so.
  Future<bool> _check() async {
    if (_busy) return false;
    _busy = true;
    setState(() => _status = _Status.checking);
    try {
      final before = await _before;
      final tags = await widget.editor.load(widget.postId);
      if (!mounted) return true;
      if (before == null ? _hasEdit(tags) : !setEquals(tags, before)) {
        Navigator.of(context).pop(tags);
        return true;
      }
    } catch (_) {
      // Can't tell, so the page stays open.
    } finally {
      _busy = false;
    }
    if (mounted) setState(() => _status = _Status.notSaved);
    return false;
  }

  bool _hasEdit(Set<String> tags) =>
      tags.containsAll(widget.added) && !widget.removed.any(tags.contains);

  void _reload() {
    setState(() {
      _shown = false;
      _left = false;
      _status = _Status.opening;
    });
    unawaited(_session?.load(_formUri));
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t.tag_edit;
    final ready = _session != null && _status != _Status.checking;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.site),
        actions: [
          IconButton(
            tooltip: t.browser_check,
            onPressed: ready ? () => unawaited(_check()) : null,
            icon: const KurumiIcon(KurumiIcons.check),
          ),
          IconButton(
            tooltip: t.browser_reload,
            onPressed: ready ? _reload : null,
            icon: const KurumiIcon(KurumiIcons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (_status == _Status.opening || _status == _Status.checking)
              const LinearProgressIndicator(),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(switch (_status) {
                _Status.opening || _Status.filled => t.browser_steps,
                _Status.noForm => t.browser_no_form,
                _Status.checking => t.browser_checking,
                _Status.notSaved => t.browser_not_saved(site: widget.site),
                _Status.failed => t.browser_failed(site: widget.site),
              }),
            ),
            Expanded(
              child: EmbeddedBrowserHost(
                factory: ref.watch(embeddedBrowserFactoryProvider),
                initialUri: _formUri,
                onReady: (session) async {
                  if (mounted) setState(() => _session = session);
                },
                onSessionClosing: () => _session = null,
                onEvent: (event) {
                  switch (event.kind) {
                    case BrowserEventKind.navigationStarted:
                      _left = true;
                    case BrowserEventKind.navigationCompleted:
                      unawaited(_onPageLoaded());
                    case BrowserEventKind.urlChanged ||
                        BrowserEventKind.loadError:
                      break;
                  }
                },
                onFailure: (_) {
                  if (mounted) setState(() => _status = _Status.failed);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Puts the tags into the form of the page and shows it. The person has to
/// send it. Gives 1 if there is a form, and 0 otherwise.
String fillTagFormScript({
  required Set<String> added,
  required Set<String> removed,
}) => '''
(function (added, removed) {
  var forms = Array.prototype.filter.call(document.forms, function (form) {
    return form.querySelector('textarea[name="tags"]') &&
      (form.id === 'edit_form' ||
        (form.getAttribute('action') || '').indexOf('edit_post.php') >= 0);
  });
  if (!forms.length) return 0;
  var form = forms[0];
  var area = form.querySelector('textarea[name="tags"]');
  var tags = area.value.split(/\\s+/).filter(function (tag) {
    return tag && removed.indexOf(tag) < 0;
  });
  added.forEach(function (tag) {
    if (tags.indexOf(tag) < 0) tags.push(tag);
  });
  area.value = tags.join(' ');
  for (var e = form; e && e !== document.body; e = e.parentElement) {
    if (getComputedStyle(e).display === 'none') e.style.display = 'block';
  }
  form.scrollIntoView();
  return 1;
})(${jsonEncode(added.toList())}, ${jsonEncode(removed.toList())})''';
