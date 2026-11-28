import 'dart:math' as math;

import 'package:app_settings/app_settings.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;
import 'package:workmanager/workmanager.dart';

import 'api.dart';
import 'config.dart';
import 'format.dart';

/// Expiry reminders scheduled on the phone itself (no server push, no Firebase).
///
/// Each time the customer app opens or their vehicles change, this reloads their vehicles and schedules a
/// notification on each reminder day before a document expires. The days and time come from the admin's
/// Settings → Alerts & security (the same schedule as the SMS/WhatsApp alerts); by default 15 and 10 days before,
/// then every day from 5 days to 1 day before, at 9 AM India time.
/// Reminders that fall on the same day are combined into one notification. They fire even when the app is closed
/// or the phone is offline. Android and iOS only; on the web this does nothing.
///
/// Customers set nothing: reminders start on sign-in, and a background refresh (about twice a day on Android,
/// whenever iOS allows on iPhone) re-reads the dates so renewals done by JMR are picked up without opening the app.
/// The only step is the one-time "Allow notifications" prompt that Android 13+ and iOS require.
class LocalReminders {
  LocalReminders._();
  static final LocalReminders instance = LocalReminders._();

  /// Used until the server's schedule has loaded once (and if it cannot be reached).
  static const List<int> defaultDaysBefore = <int>[15, 10, 5, 4, 3, 2, 1];
  static const int defaultHour = 9;

  /// iOS keeps at most 64 pending notifications per app; stay below that. The rest are scheduled on a later open.
  static const int maxPending = 60;

  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  bool _initialised = false;
  bool _asked = false;
  Future<void>? _running;

  bool get _available => AppConfig.isMobileApp;

  /// Whether the phone lets the app show notifications. null until checked (and always null on the web).
  /// The customer app shows an "Allow notifications" banner while this is false.
  final ValueNotifier<bool?> notificationsAllowed = ValueNotifier<bool?>(null);

  static const NotificationDetails _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'expiry_reminders',
      'Expiry reminders',
      channelDescription: 'Reminders before your vehicle documents and licences expire.',
      importance: Importance.high,
      priority: Priority.high,
    ),
    iOS: DarwinNotificationDetails(presentAlert: true, presentBadge: false, presentSound: true),
  );

  Future<void> _init() async {
    if (_initialised) return;
    tz_data.initializeTimeZones();
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(requestAlertPermission: false, requestBadgePermission: false, requestSoundPermission: false),
      ),
    );
    _initialised = true;
  }

  /// Asks for notification permission once per launch (Android 13+ and iOS show the system prompt only the first time).
  Future<void> _askPermission() async {
    if (_asked) return;
    _asked = true;
    if (defaultTargetPlatform == TargetPlatform.android) {
      await _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission();
    } else if (defaultTargetPlatform == TargetPlatform.iOS) {
      await _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()?.requestPermissions(alert: true, sound: true);
    }
  }

  /// Asks the phone whether notifications are allowed and updates [notificationsAllowed].
  Future<bool?> checkAllowed() async {
    if (!_available) return null;
    bool? allowed;
    try {
      await _init();
      if (defaultTargetPlatform == TargetPlatform.android) {
        allowed = await _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.areNotificationsEnabled();
      } else if (defaultTargetPlatform == TargetPlatform.iOS) {
        allowed = (await _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()?.checkPermissions())?.isEnabled;
      }
    } catch (error) {
      debugPrint('Could not check notification permission: $error');
    }
    notificationsAllowed.value = allowed;
    return allowed;
  }

  /// "Allow notifications" button: shows the system prompt again where the phone still allows it, otherwise opens
  /// this app's notification settings. Coming back to the app re-checks and reschedules (see CustomerShell).
  Future<void> enable() async {
    if (!_available) return;
    try {
      await _init();
      if (defaultTargetPlatform == TargetPlatform.android) {
        await _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission();
      } else if (defaultTargetPlatform == TargetPlatform.iOS) {
        await _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()?.requestPermissions(alert: true, sound: true);
      }
      // After a customer has said no, Android and iOS stop showing the prompt; send them to Settings instead.
      if (await checkAllowed() != true) await AppSettings.openAppSettings(type: AppSettingsType.notification);
    } catch (error) {
      debugPrint('Could not turn on notifications: $error');
    }
    await sync();
  }

  /// Name of the background refresh task (also listed in ios/Runner/Info.plist under BGTaskSchedulerPermittedIdentifiers).
  static const String backgroundTask = 'in.ljmr.ljmr.reminder_refresh';

  /// Reloads the customer's vehicles and replaces every scheduled reminder. Safe to call often.
  /// [background] is true inside the background refresh, where no permission prompt can be shown.
  Future<void> sync({bool background = false}) {
    if (!_available) return Future<void>.value();
    return _running ??= _sync(background).whenComplete(() => _running = null);
  }

  /// Starts the background refresh (call once a customer is signed in). Safe to call often.
  Future<void> startBackgroundRefresh() async {
    if (!_available) return;
    try {
      await Workmanager().registerPeriodicTask(backgroundTask, backgroundTask, frequency: const Duration(hours: 12));
    } catch (error) {
      debugPrint('Background reminder refresh not started: $error');
    }
  }

  Future<void> _sync(bool background) async {
    try {
      await _init();
      await _scheduleAll();
      // Ask for permission only after scheduling, so an unanswered prompt never holds reminders up. iOS drops
      // reminders scheduled before notifications are allowed, so schedule once more as soon as they are.
      if (!background) {
        final bool before = notificationsAllowed.value == true;
        await _askPermission();
        final bool? allowed = await checkAllowed();
        if (allowed == true && !before) await _scheduleAll();
      }
    } catch (error) {
      // Reminders are a convenience; SMS/WhatsApp/email and the in-app inbox still cover expiries.
      debugPrint('Expiry reminders not scheduled: $error');
    }
  }

  /// Reloads the customer's vehicles and replaces every scheduled reminder.
  Future<void> _scheduleAll() async {
    final List<Json> vehicles = await ApiClient.instance.items('/api/vehicles', query: <String, String>{'limit': '100'});
    final ReminderSchedule schedule = await _schedule();
    final tz.Location india = tz.getLocation('Asia/Kolkata');
    final tz.TZDateTime nowIndia = tz.TZDateTime.now(india);
    final List<Reminder> reminders = planReminders(
      vehicles,
      DateTime(nowIndia.year, nowIndia.month, nowIndia.day, nowIndia.hour, nowIndia.minute),
      schedule: schedule,
    );
    await _plugin.cancelAll();
    int id = 1;
    for (final Reminder r in reminders.take(maxPending)) {
      await _plugin.zonedSchedule(
        id: id++,
        title: r.title,
        body: r.body,
        scheduledDate: tz.TZDateTime(india, r.day.year, r.day.month, r.day.day, schedule.hour, schedule.minute),
        notificationDetails: _details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
    final int pending = (await _plugin.pendingNotificationRequests()).length;
    debugPrint('Expiry reminders: ${math.min(reminders.length, maxPending)} planned, $pending scheduled on this phone');
  }


  Future<ReminderSchedule> _schedule() async {
    try {
      return ReminderSchedule.fromJson(await ApiClient.instance.getMap('/api/reminder-schedule'));
    } catch (_) {
      return const ReminderSchedule();
    }
  }

  /// Removes every scheduled reminder and stops the background refresh (sign-out, or the session ended).
  Future<void> clear() async {
    if (!_available) return;
    try {
      await Workmanager().cancelByUniqueName(backgroundTask);
    } catch (_) {
      // Nothing was registered.
    }
    try {
      await _init();
      await _plugin.cancelAll();
    } catch (error) {
      debugPrint('Expiry reminders not cleared: $error');
    }
  }
}

/// Reminder days (0 = the expiry day itself) and time of day, India time.
/// After a document has expired, [expiredNotices] more reminders follow: the day after expiry, then once a week.
class ReminderSchedule {
  const ReminderSchedule({
    this.daysBefore = LocalReminders.defaultDaysBefore,
    this.hour = LocalReminders.defaultHour,
    this.minute = 0,
    this.expiredNotices = 4,
  });

  factory ReminderSchedule.fromJson(Json data) {
    final List<int> days = (data['days'] is List ? data['days'] as List<dynamic> : <dynamic>[])
        .map((dynamic d) => int.tryParse('$d'))
        .whereType<int>()
        .where((int d) => d >= 0 && d <= 365)
        .toSet()
        .toList();
    final List<String> time = '${data['send_time'] ?? ''}'.split(':');
    final int? hour = int.tryParse(time.first), minute = time.length > 1 ? int.tryParse(time[1]) : 0;
    return ReminderSchedule(
      daysBefore: days.isEmpty ? LocalReminders.defaultDaysBefore : days,
      hour: hour != null && hour >= 0 && hour < 24 ? hour : LocalReminders.defaultHour,
      minute: minute != null && minute >= 0 && minute < 60 ? minute : 0,
    );
  }

  final List<int> daysBefore;
  final int hour;
  final int minute;
  final int expiredNotices;
}

/// Renewal statuses meaning the customer has already paid and JMR is renewing the document: no reminders for it.
const Set<String> _renewalUnderway = <String>{'payment_pending', 'new', 'assigned', 'in_progress'};

/// One notification: everything that falls due on [day].
class Reminder {
  const Reminder(this.day, this.title, this.body);
  final DateTime day;
  final String title;
  final String body;
}

/// Works out the reminder notifications for [vehicles], soonest first. Kept separate so it can be tested.
List<Reminder> planReminders(List<Json> vehicles, DateTime now, {ReminderSchedule schedule = const ReminderSchedule()}) {
  final DateTime today = DateTime(now.year, now.month, now.day);
  // A reminder for today is only useful if its time has not passed yet.
  final bool todayStillAhead = now.hour * 60 + now.minute < schedule.hour * 60 + schedule.minute;
  final Map<DateTime, List<(String, String, int)>> byDay = <DateTime, List<(String, String, int)>>{};
  bool usable(DateTime day) => !(day.isBefore(today) || (day == today && !todayStillAhead));
  for (final Json v in vehicles) {
    if ('${v['approval_status'] ?? 'approved'}' != 'approved') continue;
    final String number = '${v['vehicle_number'] ?? ''}'.toUpperCase();
    final dynamic renewals = v['active_renewals'];
    for (final List<String> field in kValidityFields) {
      // Already paid for and being renewed by JMR: do not keep asking the customer to renew it.
      if (renewals is Map && _renewalUnderway.contains('${renewals[field[2]]}')) continue;
      final DateTime? expiry = parseDate(v[field[1]]);
      if (expiry == null) continue;
      final DateTime expires = DateTime(expiry.year, expiry.month, expiry.day);
      for (final int before in schedule.daysBefore) {
        final DateTime day = DateTime(expires.year, expires.month, expires.day - before);
        if (!usable(day)) continue;
        byDay.putIfAbsent(day, () => <(String, String, int)>[]).add((field[0], number, before));
      }
      // Expired: the day after expiry, then once a week, until it is renewed. The next few are scheduled;
      // each sync (app open, or the twice-daily background refresh) schedules the following ones.
      int added = 0;
      for (int after = 1; added < schedule.expiredNotices && after <= 3660; after += 7) {
        final DateTime day = DateTime(expires.year, expires.month, expires.day + after);
        if (!usable(day)) continue;
        byDay.putIfAbsent(day, () => <(String, String, int)>[]).add((field[0], number, -after));
        added++;
      }
    }
  }
  final List<DateTime> days = byDay.keys.toList()..sort();
  return days.map((DateTime day) {
    final List<(String, String, int)> items = byDay[day]!..sort(((String, String, int) a, (String, String, int) b) => a.$3.compareTo(b.$3));
    // d >= 0: days before expiry; d < 0: days since it expired.
    String when(int d) => d < 0 ? 'has expired' : (d == 0 ? 'expires today' : (d == 1 ? 'expires tomorrow' : 'expires in $d days'));
    if (items.length == 1) {
      final (String name, String number, int d) = items.first;
      final String vehicle = number.isEmpty ? 'Your vehicle' : number;
      return d < 0
          ? Reminder(day, '$name has expired', '$vehicle: driving with an expired $name can mean fines. Renew it with JMR now.')
          : Reminder(day, '$name ${when(d)}', '$vehicle: renew it with JMR before it lapses.');
    }
    final List<String> lines = items.take(3).map(((String, String, int) i) => '${i.$2.isEmpty ? '' : '${i.$2} '}${i.$1} ${when(i.$3)}').toList();
    final int more = items.length - lines.length;
    final bool anyExpired = items.any(((String, String, int) i) => i.$3 < 0);
    return Reminder(
      day,
      anyExpired ? '${items.length} documents need renewal' : '${items.length} documents expire soon',
      '${lines.join(', ')}${more > 0 ? ' and $more more' : ''}. Renew with JMR.',
    );
  }).toList();
}

/// Entry point of the background refresh. Runs in its own isolate, even when the app is closed.
@pragma('vm:entry-point')
void reminderRefreshDispatcher() {
  Workmanager().executeTask((String task, Map<String, dynamic>? inputData) async {
    try {
      await ApiClient.instance.restoreToken();
      await LocalReminders.instance.sync(background: true);
    } catch (error) {
      debugPrint('Background reminder refresh failed: $error');
    }
    // Always report success: a failed refresh keeps the reminders already scheduled, and the next run tries again.
    return true;
  });
}

/// Call once at start-up (before runApp) on Android and iOS.
Future<void> initBackgroundReminders() async {
  if (!AppConfig.isMobileApp) return;
  try {
    await Workmanager().initialize(reminderRefreshDispatcher);
  } catch (error) {
    debugPrint('Background reminder refresh unavailable: $error');
  }
}
