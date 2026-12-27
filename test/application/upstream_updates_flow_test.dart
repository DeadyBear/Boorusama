// Package imports:
import 'package:flutter_test/flutter_test.dart';

// Project imports:
import 'package:boorusama/core/upstream_updates/providers.dart';
import 'package:boorusama/core/upstream_updates/widgets.dart';

import 'support/app_flow_finders.dart';
import 'support/headless_app_harness.dart';

void main() {
  testWidgets('shows what is new in the original project', (tester) async {
    final harness = await HeadlessAppHarness.mount(
      tester,
      additionalOverrides: [
        upstreamCommitProvider.overrideWithValue('base'),
        upstreamCommitsFetcherProvider.overrideWithValue(
          (_) async => [
            const UpstreamCommit(sha: 'abc1234def', title: 'feat: new thing'),
            const UpstreamCommit(sha: 'base', title: 'old thing'),
          ],
        ),
      ],
    );
    await harness.waitForListing(postId: 101);
    final t = appStrings(tester).upstream_updates;
    final button = find.byTooltip(t.title);
    await harness.pumpUntilFound(button);

    await tester.tap(button);
    await harness.pumpUntilFound(find.byType(UpstreamUpdatesPage));
    await harness.settle();
    expect(find.text(t.count(n: 1)), findsOneWidget);
    expect(find.text('feat: new thing'), findsOneWidget);
    expect(find.text('old thing'), findsNothing);

    // The arrow goes away once seen.
    await tester.binding.handlePopRoute();
    await harness.settle();
    expect(button, findsNothing);
    expect(tester.takeException(), isNull);
  });
}
