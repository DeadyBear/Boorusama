// Package imports:
import 'package:flutter_test/flutter_test.dart';
import 'package:kurumi/material.dart';

// Project imports:
import 'package:boorusama/core/tags/edit/src/tag_edit_browser_page.dart';
import 'package:boorusama/core/tags/edit/types.dart';
import 'package:boorusama/core/tags/edit/widgets.dart';
import 'package:boorusama/foundation/browser/types.dart';

import '../support/fake_embedded_browser.dart';
import 'support/app_flow_finders.dart';
import 'support/headless_app_harness.dart';

void main() {
  Future<HeadlessAppHarness> mount(
    WidgetTester tester,
    TagEditor? editor, {
    EmbeddedBrowserSession? browser,
  }) async {
    final harness = await HeadlessAppHarness.mount(
      tester,
      createRuntime: (backend) {
        backend
          ..tagEditor = editor
          ..autocompleteTags.addAll(['red_eyes', 'red_hair']);
        return backend.createRuntime(
          embeddedBrowserFactory: FakeEmbeddedBrowserFactory(
            sessions: [?browser],
          ),
        );
      },
    );
    await harness.waitForListing(postId: 101);
    return harness;
  }

  Finder saveButton() => find.descendant(
    of: find.byType(AppBar),
    matching: find.byType(TextButton),
  );

  Finder chipButton(String tag, String tooltip) => find.descendant(
    of: find.byKey(ValueKey(tag)),
    matching: find.byTooltip(tooltip),
  );

  testWidgets('adds and removes tags of a post', (tester) async {
    final editor = _FakeTagEditor();
    final harness = await mount(tester, editor);
    final t = appStrings(tester).tag_edit;

    await harness.driver.openPostMenu(101);
    await harness.driver.choosePostMenuAction(t.entry);
    await harness.settle();
    expect(tester.widget<TextButton>(saveButton()).onPressed, isNull);

    await tester.tap(chipButton('cat', t.remove));
    await harness.settle();
    // Taken back and removed again.
    await tester.tap(chipButton('cat', t.restore));
    await harness.settle();
    expect(tester.widget<TextButton>(saveButton()).onPressed, isNull);
    await tester.tap(chipButton('cat', t.remove));

    await tester.enterText(find.byType(EditableText).last, 'smile hat red');
    await tester.pump(const Duration(seconds: 1));
    await harness.settle();
    await tester.tap(find.textContaining('eyes', findRichText: true).last);
    await harness.settle();
    expect(find.text(t.save_changes(added: 3, removed: 1)), findsOneWidget);

    // The site refuses at first, and nothing is lost.
    editor.problem = TagEditProblem.notSaved;
    await tester.tap(saveButton());
    await harness.settle();
    await tester.tap(find.text(t.keep_editing));
    await harness.settle();
    expect(find.text(t.save_changes(added: 3, removed: 1)), findsOneWidget);

    editor.problem = null;
    await tester.tap(saveButton());
    await harness.settle();
    expect(editor.tags[101], {'blue_hair', 'smile', 'hat', 'red_eyes'});
    expect(saveButton(), findsNothing);
    expect(postTile(101), findsOneWidget);

    await tester.pump(const Duration(seconds: 10));
    expect(tester.takeException(), isNull);
  });

  testWidgets('lets a person solve a captcha on the site', (tester) async {
    final browser = FakeEmbeddedBrowserSession();
    final editor = _FakeTagEditor();
    final script = fillTagFormScript(added: {'smile'}, removed: {'cat'});
    browser.javascriptResults[script] = 1;
    final harness = await mount(tester, editor, browser: browser);
    final t = appStrings(tester).tag_edit;
    const site = 'headless.booru.test';

    Future<void> openPage() async {
      browser
        ..emit(const BrowserEvent(kind: BrowserEventKind.navigationStarted))
        ..emit(const BrowserEvent(kind: BrowserEventKind.navigationCompleted));
      await harness.settle();
    }

    await harness.driver.openPostMenu(101);
    await harness.driver.choosePostMenuAction(t.entry);
    await harness.settle();
    await tester.tap(chipButton('cat', t.remove));
    await tester.enterText(find.byType(EditableText).last, 'smile');
    await tester.pump(const Duration(seconds: 1));
    editor.saveProblem = TagEditProblem.needsCaptcha;
    await tester.tap(saveButton());
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(browser.loadedUris, [editor.formUri(101)]);

    await openPage();
    expect(find.text(t.browser_steps), findsOneWidget);

    // The same page reported twice isn't an answer.
    final loads = editor.loads;
    browser.emit(
      const BrowserEvent(kind: BrowserEventKind.navigationCompleted),
    );
    await harness.settle();
    expect(editor.loads, loads);

    // A wrong captcha: the site shows the form again.
    await openPage();
    expect(find.text(t.browser_not_saved(site: site)), findsOneWidget);

    editor.tags[101] = {'blue_hair', 'smile'};
    await openPage();
    expect(find.byType(TagEditBrowserPage), findsNothing);
    expect(find.byType(TagEditPage), findsNothing);
    expect(postTile(101), findsOneWidget);

    await tester.pump(const Duration(seconds: 10));
    expect(tester.takeException(), isNull);
  });

  testWidgets('asks before changes are thrown away', (tester) async {
    final editor = _FakeTagEditor();
    final harness = await mount(tester, editor);
    final t = appStrings(tester).tag_edit;
    await harness.driver.openPostMenu(101);
    await harness.driver.choosePostMenuAction(t.entry);
    await harness.settle();
    await tester.tap(chipButton('cat', t.remove));
    await harness.settle();

    await tester.binding.handlePopRoute();
    await harness.settle();
    await tester.tap(find.text(t.keep_editing));
    await harness.settle();
    expect(saveButton(), findsOneWidget);

    await tester.binding.handlePopRoute();
    await harness.settle();
    await tester.tap(find.text(t.discard));
    await harness.settle();
    expect(saveButton(), findsNothing);
    expect(editor.tags[101], {'cat', 'blue_hair'});
    expect(tester.takeException(), isNull);
  });

  testWidgets('explains why a post cannot be edited', (tester) async {
    final harness = await mount(
      tester,
      _FakeTagEditor()..problem = TagEditProblem.notSignedIn,
    );
    final t = appStrings(tester).tag_edit;
    await harness.driver.openPostMenu(101);
    await harness.driver.choosePostMenuAction(t.entry);
    await harness.settle();

    expect(
      find.text(t.not_signed_in(site: 'headless.booru.test')),
      findsOneWidget,
    );
    expect(find.text(t.open_site), findsOneWidget);
  });

  testWidgets('is not offered where tags cannot be edited', (tester) async {
    final harness = await mount(tester, null);
    await harness.driver.openPostMenu(101);

    expect(find.text(appStrings(tester).tag_edit.entry), findsNothing);
  });

  test('leaves out what a site takes as an instruction', () {
    expect(
      parseTypedTags(' Hat  -cat rating:e :d fate:zero parent:12 '),
      {'hat', ':d', 'fate:zero'},
    );
  });
}

class _FakeTagEditor implements TagEditor {
  final tags = <int, Set<String>>{
    101: {'cat', 'blue_hair'},
  };
  TagEditProblem? problem;
  TagEditProblem? saveProblem;
  var loads = 0;

  @override
  Uri formUri(int postId) =>
      Uri.parse('https://headless.booru.test/index.php?id=$postId');

  @override
  Future<Set<String>> load(int postId) async {
    loads++;
    if (problem case final problem?) throw TagEditException(problem);
    return tags[postId]!;
  }

  @override
  Future<Set<String>> save(
    int postId, {
    required Set<String> added,
    required Set<String> removed,
  }) async {
    if (saveProblem ?? problem case final problem?) {
      throw TagEditException(problem);
    }
    return tags[postId] = {...tags[postId]!.difference(removed), ...added};
  }
}
