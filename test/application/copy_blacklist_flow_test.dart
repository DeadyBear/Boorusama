// Flutter imports:
import 'package:flutter/services.dart';

// Package imports:
import 'package:flutter_test/flutter_test.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import 'package:boorusama/core/blacklists/providers.dart';
import 'package:boorusama/core/blacklists/widgets.dart';
import 'package:boorusama/core/router.dart';

import 'support/app_flow_finders.dart';
import 'support/headless_app_harness.dart';

void main() {
  testWidgets('copies one, all or the found blacklisted tags', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final harness = await HeadlessAppHarness.mount(tester);
    await harness.settle();
    final blacklist = harness.read(globalBlacklistedTagsProvider.notifier);
    final t = appStrings(tester).blacklisted_tags;
    final copyAll = find.byTooltip(t.copy_all);

    GoRouter.of(
      tester.element(postGrid().first),
    ).push('/global_blacklisted_tags').ignore();
    await harness.pumpUntilFound(find.byType(BlacklistedTagsViewScaffold));
    await harness.settle();
    expect(copyAll, findsNothing);

    await blacklist.addTag('long_hair score:<0');
    await blacklist.addTag('dog');
    await harness.pumpUntilFound(copyAll);
    await tester.tap(copyAll);
    await harness.settle();
    expect(copied!.split('\n'), unorderedEquals(['long_hair score:<0', 'dog']));
    expect(find.text(t.copied(n: 2)), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));

    await tester.enterText(find.byType(TextField), 'hair');
    await harness.settle();
    await tester.tap(copyAll);
    await harness.settle();
    expect(copied, 'long_hair score:<0');
    await tester.pump(const Duration(seconds: 4));

    await tester.enterText(find.byType(TextField), 'do');
    await harness.settle();
    await tester.tap(find.byWidgetPredicate((e) => e is KurumiPopupMenuButton));
    await harness.settle();
    await tester.tap(find.text('Copy'));
    await harness.settle();
    expect(copied, 'dog');
    await tester.pump(const Duration(seconds: 4));
    expect(tester.takeException(), isNull);
  });
}
