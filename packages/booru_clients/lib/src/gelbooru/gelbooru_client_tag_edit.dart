// Package imports:
import 'package:dio/dio.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;

import 'gelbooru_session.dart';

enum GelbooruTagEditProblem {
  notLoggedIn,

  /// The page has no form to edit the post with, as for a locked post.
  noForm,

  /// The form asks for proof that a person is sending it.
  captcha,

  /// The tags are the same after sending the form.
  unchanged,
}

class GelbooruTagEditException implements Exception {
  const GelbooruTagEditException(this.problem);

  final GelbooruTagEditProblem problem;

  @override
  String toString() => 'GelbooruTagEditException: ${problem.name}';
}

/// The form that a post page edits the post with.
///
/// It is sent back the way a browser would, so that the rating, the source and
/// the site's own tokens stay as they are.
class GelbooruEditForm {
  const GelbooruEditForm._(
    this.action,
    this.fields,
    this.tags, {
    required this.hasCaptcha,
  });

  static GelbooruEditForm? parse(String? page, {required Uri pageUri}) {
    final document = html.parse(page);
    final forms = document
        .querySelectorAll('form')
        .where((e) => e.querySelector('textarea[name="tags"]') != null);
    final form =
        forms.where((e) => e.id == 'edit_form').firstOrNull ??
        forms.where((e) => _actionOf(e).contains('edit_post.php')).firstOrNull;
    if (form == null) return null;

    final action = pageUri.resolve(_actionOf(form));
    // The request carries the session.
    if (action.origin != pageUri.origin) return null;

    final fields = <String, List<String>>{};
    void add(String? name, String value) {
      if (name != null && name.isNotEmpty) (fields[name] ??= []).add(value);
    }

    var submitted = false;
    for (final element in form.querySelectorAll('input, select, textarea')) {
      final attributes = element.attributes;
      final name = attributes['name'];
      if (attributes.containsKey('disabled')) continue;

      switch (element.localName) {
        case 'textarea':
          add(name, element.text);
        case 'select':
          final options = element.querySelectorAll('option');
          final selected =
              options
                  .where((e) => e.attributes.containsKey('selected'))
                  .firstOrNull ??
              options.firstOrNull;
          if (selected != null) {
            add(name, selected.attributes['value'] ?? selected.text.trim());
          }
        default:
          final value = attributes['value'];
          switch (attributes['type']?.toLowerCase()) {
            case 'radio' || 'checkbox':
              if (attributes.containsKey('checked')) add(name, value ?? 'on');
            case 'submit':
              if (!submitted) add(name, value ?? '');
              submitted = true;
            case 'button' || 'reset' || 'file' || 'image':
              break;
            default:
              add(name, value ?? '');
          }
      }
    }

    // A script on the page sets this, to tell browsers from simple bots.
    if (fields.containsKey('pconf')) fields['pconf'] = ['1'];

    // The token is on the page, but not always inside of the form.
    if (!fields.containsKey(_token)) {
      final token = document
          .querySelector('input[name="$_token"]')
          ?.attributes['value'];
      if (token != null) fields[_token] = [token];
    }

    final tags = _split(fields['tags']?.firstOrNull ?? '');
    if (tags.isEmpty) return null;

    return GelbooruEditForm._(
      action,
      fields,
      tags,
      hasCaptcha: form.querySelector(_captcha) != null,
    );
  }

  static const _token = 'csrf-token';

  static const _captcha =
      '[data-sitekey], [class*="captcha"], [id*="captcha"], '
      '[name*="captcha"], [src*="captcha"], .cf-turnstile';

  static String _actionOf(Element form) => form.attributes['action'] ?? '';

  static Set<String> _split(String tags) =>
      tags.split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toSet();

  final Uri action;
  final Map<String, List<String>> fields;
  final Set<String> tags;
  final bool hasCaptcha;

  /// The encoded form, with other tags.
  String encode(Set<String> tags) => Uri(
    queryParameters: {
      ...fields,
      'tags': [tags.join(' ')],
    },
  ).query;
}

mixin GelbooruClientTagEdit {
  Dio get dio;

  String? get userId;
  String? get passHash;

  /// The page that has the form to edit the post with.
  Uri editPageUri({required int postId}) => Uri.parse(dio.options.baseUrl)
      .resolve('/index.php')
      .replace(
        queryParameters: {'page': 'post', 's': 'view', 'id': '$postId'},
      );

  /// The tags as they are on the site right now.
  Future<Set<String>> getEditableTags({required int postId}) async =>
      (await _loadForm(postId)).tags;

  /// Changes the tags that the post has by now, so edits that someone else made
  /// in the meantime are kept. Returns the tags the site saved, which can
  /// differ from the ones sent because of aliases and implications.
  Future<Set<String>> editTags({
    required int postId,
    required Set<String> added,
    required Set<String> removed,
  }) async {
    final form = await _loadForm(postId);
    final tags = {...form.tags.difference(removed), ...added};
    if (tags.isEmpty) throw ArgumentError('A post needs at least one tag.');
    if (_same(tags, form.tags)) return form.tags;
    if (form.hasCaptcha) {
      throw const GelbooruTagEditException(GelbooruTagEditProblem.captcha);
    }

    await dio.postUri<String>(
      form.action,
      data: form.encode(tags),
      options: _options().copyWith(
        contentType: Headers.formUrlEncodedContentType,
        followRedirects: false,
      ),
    );

    // The answer looks alike whether or not the edit was accepted.
    final saved = (await _loadForm(postId)).tags;
    if (_same(saved, form.tags)) {
      throw const GelbooruTagEditException(GelbooruTagEditProblem.unchanged);
    }
    return saved;
  }

  bool _same(Set<String> a, Set<String> b) =>
      a.length == b.length && a.containsAll(b);

  Future<GelbooruEditForm> _loadForm(int postId) async {
    final page = editPageUri(postId: postId);
    final response = await dio.getUri<String>(
      page,
      // Opening the page changes nothing, so a challenge may be solved for it.
      options: _options().copyWith(extra: const {}),
    );

    return GelbooruEditForm.parse(response.data, pageUri: page) ??
        (throw const GelbooruTagEditException(GelbooruTagEditProblem.noForm));
  }

  Options _options() {
    final (user, hash) = (userId, passHash);
    if (user == null || user.isEmpty || hash == null || hash.isEmpty) {
      throw const GelbooruTagEditException(GelbooruTagEditProblem.notLoggedIn);
    }

    return gelbooruActionOptions(
      endpoint: Uri.parse(dio.options.baseUrl),
      userId: user,
      passHash: hash,
      validateStatus: (status) => status != null && status < 400,
    ).copyWith(responseType: ResponseType.plain);
  }
}
