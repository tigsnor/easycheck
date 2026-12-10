@TestOn('browser')
library;

import 'package:easycheck/features/reminders/data/task_reminder_service.dart';
import 'package:easycheck/features/reminders/domain/task_reminder.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
      'browser reports unsupported device reminders without requesting permission',
      () async {
    final service = PlatformTaskReminderService();
    expect(await service.permission(request: true),
        ReminderPermission.unsupported);
    expect(await service.pending(), isEmpty);
    await service.listenForOpens((_) => fail('unexpected browser reminder'));
    await service.cancel(1);
    service.stopListeningForOpens();
    final reminder = TaskReminder(
      id: 1,
      key: 'step',
      dueAt: DateTime.utc(2030),
      title: '실험 단계',
      body: '예정 시간',
    );
    await expectLater(service.schedule(reminder), throwsUnsupportedError);
  });
}
