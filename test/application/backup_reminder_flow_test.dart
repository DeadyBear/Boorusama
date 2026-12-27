// Package imports:
import 'package:flutter_test/flutter_test.dart';

// Project imports:
import 'package:boorusama/core/backups/reminder/providers.dart';
import 'package:boorusama/core/backups/reminder/widgets.dart';

import 'support/app_flow_finders.dart';
import 'support/headless_app_harness.dart';

void main() {
  testWidgets('leads to the backup settings and can be put off', (
    tester,
  ) async {
    final harness = await HeadlessAppHarness.mount(
      tester,
      additionalOverrides: [
        backupReminderProvider.overrideWith(
          (ref) => ref.watch(backupReminderStateProvider).snoozedUntil == null
              ? BackupReminder.off
              : null,
        ),
      ],
    );
    await harness.waitForListing(postId: 101);
    final t = appStrings(tester).backup_reminder;
    expect(find.text(t.off), findsOneWidget);

    await tester.tap(find.text(t.set_up));
    await harness.settle();
    expect(find.byType(BackupReminderTile), findsOneWidget);
    await tester.binding.handlePopRoute();
    await harness.settle();

    await tester.tap(find.text(t.later));
    await harness.settle();
    expect(find.text(t.off), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
