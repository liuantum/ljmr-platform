import 'package:flutter_test/flutter_test.dart';
import 'package:ljmr/src/core/api.dart';
import 'package:ljmr/src/core/reminders.dart';

void main() {
  final DateTime morning = DateTime(2026, 12, 1, 7); // 7 AM, before the 9 AM reminder time

  test('schedules 15, 10 and 5..1 days before an expiry', () {
    final List<Reminder> r = planReminders(<Map<String, dynamic>>[
      <String, dynamic>{'vehicle_number': 'ts09ab1234', 'approval_status': 'approved', 'insurance_valid_until': '2026-12-31'},
    ], morning);
    expect(r.map((Reminder x) => x.day.day).toList(), <int>[16, 21, 26, 27, 28, 29, 30]);
    expect(r.first.title, 'Insurance expires in 15 days');
    expect(r.last.title, 'Insurance expires tomorrow');
    expect(r.last.body, contains('TS09AB1234'));
  });

  test('skips past days, and today once 9 AM has gone', () {
    final List<Json> v = <Json>[
      <String, dynamic>{'vehicle_number': 'A', 'pucc_valid_until': '2026-12-06'}, // 5 days ahead: reminder due today
    ];
    expect(planReminders(v, morning).first.day, DateTime(2026, 12, 1));
    expect(planReminders(v, DateTime(2026, 12, 1, 10)).first.day, DateTime(2026, 12, 2));
  });

  test('uses the admin schedule, including the expiry day itself', () {
    const ReminderSchedule schedule = ReminderSchedule(daysBefore: <int>[3, 0], hour: 18, minute: 30);
    final List<Reminder> r = planReminders(<Json>[
      <String, dynamic>{'vehicle_number': 'A', 'insurance_valid_until': '2026-12-10'},
    ], DateTime(2026, 12, 1, 7), schedule: schedule);
    expect(r.map((Reminder x) => x.day.day).toList(), <int>[7, 10]);
    expect(r.last.title, 'Insurance expires today');
    final ReminderSchedule parsed = ReminderSchedule.fromJson(<String, dynamic>{'days': <int>[15, 10, 1], 'send_time': '08:15'});
    expect(parsed.daysBefore, <int>[15, 10, 1]);
    expect(parsed.hour, 8);
    expect(parsed.minute, 15);
  });

  test('combines documents due on the same day and ignores unapproved vehicles', () {
    final List<Reminder> r = planReminders(<Json>[
      <String, dynamic>{'vehicle_number': 'A', 'insurance_valid_until': '2026-12-12', 'pucc_valid_until': '2026-12-12'},
      <String, dynamic>{'vehicle_number': 'B', 'approval_status': 'pending', 'insurance_valid_until': '2026-12-12'},
    ], morning);
    expect(r.first.title, '2 documents expire soon');
    expect(r.length, 6); // 10 days before (Dec 2) and 5..1 days before; 15 days before is already past
  });
}
