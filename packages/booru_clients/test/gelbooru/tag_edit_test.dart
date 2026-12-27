import 'dart:convert';
import 'dart:typed_data';

import 'package:booru_clients/gelbooru.dart';
import 'package:dio/dio.dart';
import 'package:test/test.dart';

void main() {
  test('sends the form back with nothing but the tags changed', () async {
    final site = _FakeSite();

    final saved = await site.client().editTags(
      postId: 7,
      added: {'red_eyes'},
      removed: {'solo'},
    );

    expect(saved, {'1girl', 'rock_&_roll', 'red_eyes'});
    final edit = site.edits.single;
    expect(edit.uri.toString(), 'https://gelbooru.com/public/edit_post.php');
    expect(edit.headers['Cookie'], 'user_id=12; pass_hash=secret');
    expect(Uri.splitQueryString(edit.data as String), {
      'rating': 'q',
      'title': 'A "title"',
      'source': 'https://example.com/?a=1&b=2',
      'tags': '1girl rock_&_roll red_eyes',
      'id': '7',
      'uid': '12',
      'pconf': '1',
      'lupdated': '1358175981',
      'submit': 'Save changes',
      'csrf-token': 'abc123',
    });
  });

  test('keeps tags that someone else added in the meantime', () async {
    final site = _FakeSite();
    final client = site.client();
    expect(await client.getEditableTags(postId: 7), hasLength(3));

    site.tags = {...site.tags, 'smile'};
    await client.editTags(postId: 7, added: {'hat'}, removed: {'solo'});

    expect(site.tags, {'1girl', 'rock_&_roll', 'smile', 'hat'});
  });

  test('says so if the site ignores the edit', () async {
    final site = _FakeSite()..accepts = false;

    await expectLater(
      site.client().editTags(postId: 7, added: {'hat'}, removed: {}),
      _throws(GelbooruTagEditProblem.unchanged),
    );
  });

  test('sends nothing without a form, or without a session', () async {
    final locked = _FakeSite()..hasForm = false;
    await expectLater(
      locked.client().editTags(postId: 7, added: {'hat'}, removed: {}),
      _throws(GelbooruTagEditProblem.noForm),
    );
    expect(locked.edits, isEmpty);

    final signedOut = _FakeSite();
    await expectLater(
      signedOut.client(passHash: null).getEditableTags(postId: 7),
      _throws(GelbooruTagEditProblem.notLoggedIn),
    );
    expect(signedOut.requests, isEmpty);
  });

  for (final captcha in [
    '<div class="g-recaptcha" data-sitekey="key"></div>',
    '<div class="cf-turnstile"></div>',
    '<img src="/captcha.php"/><input name="code"/>',
  ]) {
    test('leaves a form with a captcha to a person: $captcha', () async {
      final site = _FakeSite()..captcha = captcha;
      expect(await site.client().getEditableTags(postId: 7), hasLength(3));

      await expectLater(
        site.client().editTags(postId: 7, added: {'hat'}, removed: {}),
        _throws(GelbooruTagEditProblem.captcha),
      );
      expect(site.edits, isEmpty);
    });
  }

  test('never sends the session to another site', () async {
    final site = _FakeSite()..action = 'https://elsewhere.test/edit_post.php';

    await expectLater(
      site.client().editTags(postId: 7, added: {'hat'}, removed: {}),
      _throws(GelbooruTagEditProblem.noForm),
    );
    expect(site.edits, isEmpty);
  });

  test('refuses to remove every tag', () async {
    final site = _FakeSite();

    await expectLater(
      site.client().editTags(postId: 7, added: {}, removed: site.tags),
      throwsArgumentError,
    );
    expect(site.edits, isEmpty);
  });

  test('uses the signed session of Rule34', () async {
    final site = _FakeSite();
    final client = GelbooruV2Client(
      baseUrl: 'https://rule34.xxx/',
      userId: '12',
      passHash: 'signed|https://rule34.xxx|12.sig|token',
      dio: site.dio('https://rule34.xxx/'),
    );

    await client.editTags(postId: 7, added: {'hat'}, removed: {});

    expect(site.tags, contains('hat'));
    expect(
      site.edits.single.uri.toString(),
      'https://rule34.xxx/public/edit_post.php',
    );
    expect(
      site.edits.single.headers['Cookie'],
      'r34_uid=12.sig; __Host-session=token',
    );
  });
}

Matcher _throws(GelbooruTagEditProblem problem) => throwsA(
  isA<GelbooruTagEditException>().having((e) => e.problem, 'problem', problem),
);

class _FakeSite implements HttpClientAdapter {
  Set<String> tags = {'1girl', 'rock_&_roll', 'solo'};
  var accepts = true;
  var hasForm = true;
  var captcha = '';
  var action = './public/edit_post.php';
  final requests = <RequestOptions>[];

  List<RequestOptions> get edits => [
    for (final request in requests)
      if (request.method == 'POST') request,
  ];

  Dio dio(String url) =>
      Dio(BaseOptions(baseUrl: url))..httpClientAdapter = this;

  GelbooruClient client({String? passHash = 'secret'}) => GelbooruClient(
    userId: '12',
    passHash: passHash,
    dio: dio('https://gelbooru.com/'),
  );

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (options.method == 'POST') {
      if (accepts) {
        tags = Uri.splitQueryString(
          options.data as String,
        )['tags']!.split(' ').toSet();
      }
      return ResponseBody.fromString('', 302);
    }
    expect(options.uri.queryParameters, {
      'page': 'post',
      's': 'view',
      'id': '7',
    });
    return ResponseBody.fromString(_page, 200);
  }

  String get _page =>
      '''
<html><body>
<form action="index.php?page=search" method="post"><input name="tags"/></form>
<input type="hidden" name="csrf-token" value="abc123"/>
${hasForm ? _form : ''}
</body></html>''';

  String get _form =>
      '''
<form method="post" action="$action" id="edit_form" name="edit_form" style="display:none">
<table><tr><td>Rating<br />
<input type="radio" name="rating" value="e" />Explicit
<input type="radio" name="rating" checked="checked" value="q" />Questionable
<input type="radio" name="rating" value="s" />Safe
</td></tr>
<tr><td><input type="text" name="title" value="A &quot;title&quot;" /></td></tr>
<tr><td><input type="text" name="source" value="https://example.com/?a=1&amp;b=2" /></td></tr>
<tr><td><textarea id="tags" name="tags">${const HtmlEscape().convert(tags.join(' '))} </textarea></td></tr>
<tr><td><input type="checkbox" name="notify" value="1" /></td></tr>
<tr><td><input type="hidden" name="id" value="7" /></td></tr>
<tr><td><input type="hidden" name="uid" value="12" /></td></tr>
<tr><td><input type="hidden" name="pconf" id="pconf" value="0"/></td></tr>
<tr><td><input type="hidden" name="lupdated" value="1358175981"/></td></tr>
<tr><td>$captcha</td></tr>
<tr><td><input type="submit" name="submit" value="Save changes" /></td></tr>
</table></form>''';

  @override
  void close({bool force = false}) {}
}
