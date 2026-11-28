import 'package:flutter_test/flutter_test.dart';
import 'package:ljmr/src/core/api.dart';
import 'package:ljmr/src/core/reminders.dart';

void main() {
  final DateTime morning = DateTime(2026, 12, 1, 7); // 7 AM, before the 9 AM reminder time

  test('schedules 15, 10 and 5..1 days before an expiry', () {
    final List<Reminder> r = planReminders(<Map<String, dynamic>>[
      <String, dynamic>{'vehicle_number': 'ts09ab1234', 'approval_status': 'approved', 'insurance_valid_until': '2026-12-31'},
    ], morning);
    expect(r.take(7).map((Reminder x) => x.day.day).toList(), <int>[16, 21, 26, 27, 28, 29, 30]);
    expect(r.first.title, 'Insurance expires in 15 days');
    expect(r[6].title, 'Insurance expires tomorrow');
    expect(r[6].body, contains('TS09AB1234'));
    // Then, if it is not renewed: the day after expiry and once a week.
    expect(r.skip(7).map((Reminder x) => x.day).toList(), <DateTime>[DateTime(2027, 1, 1), DateTime(2027, 1, 8), DateTime(2027, 1, 15), DateTime(2027, 1, 22)]);
    expect(r[7].title, 'Insurance has expired');
  });

  test('skips past days, and today once 9 AM has gone', () {
    final List<Json> v = <Json>[
      <String, dynamic>{'vehicle_number': 'A', 'pucc_valid_until': '2026-12-06'}, // 5 days ahead: reminder due today
    ];
    expect(planReminders(v, morning).first.day, DateTime(2026, 12, 1));
    expect(planReminders(v, DateTime(2026, 12, 1, 10)).first.day, DateTime(2026, 12, 2));
  });

  test('uses the admin schedule, including the expiry day itself', () {
    const ReminderSchedule schedule = ReminderSchedule(daysBefore: <int>[3, 0], hour: 18, minute: 30, expiredNotices: 0);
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
    // 10 days before (Dec 2) and 5..1 days before (15 days before is already past), then 4 after-expiry notices.
    expect(r.length, 10);
    expect(r[6].title, '2 documents need renewal');
  });

  test('keeps reminding weekly about a document that has already expired', () {
    final List<Reminder> r = planReminders(<Json>[
      <String, dynamic>{'vehicle_number': 'ap05ta6605', 'pucc_valid_until': '2026-11-20'}, // expired 11 days before Dec 1
    ], morning);
    expect(r.map((Reminder x) => x.day).toList(), <DateTime>[DateTime(2026, 12, 5), DateTime(2026, 12, 12), DateTime(2026, 12, 19), DateTime(2026, 12, 26)]);
    expect(r.first.title, 'Pollution (PUC) has expired');
    expect(r.first.body, contains('AP05TA6605'));
  });

  test('no reminders for a document the customer already paid to renew', () {
    Json vehicle(String status) => <String, dynamic>{
      'vehicle_number': 'A',
      'insurance_valid_until': '2026-11-25',
      'active_renewals': <String, dynamic>{'Insurance': status},
    };
    for (final String underway in <String>['payment_pending', 'new', 'assigned', 'in_progress']) {
      expect(planReminders(<Json>[vehicle(underway)], morning), isEmpty, reason: underway);
    }
    // Declined (or finished without a new date): reminders continue.
    expect(planReminders(<Json>[vehicle('declined')], morning), isNotEmpty);
  });
}
