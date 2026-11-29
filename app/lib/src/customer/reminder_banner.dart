import 'package:material_ui/material_ui.dart' hide Text;

import '../core/i18n.dart';
import '../core/reminders.dart';
import '../core/widgets.dart';

/// Shown at the top of the customer app while notifications are blocked, so expiry reminders can reach the phone.
/// Hidden as soon as notifications are allowed (and never shown on the web).
class ReminderPermissionBanner extends StatefulWidget {
  const ReminderPermissionBanner({super.key});

  @override
  State<ReminderPermissionBanner> createState() => _ReminderPermissionBannerState();
}

class _ReminderPermissionBannerState extends State<ReminderPermissionBanner> {
  bool _busy = false;

  Future<void> _allow() async {
    setState(() => _busy = true);
    await LocalReminders.instance.enable();
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool?>(
      valueListenable: LocalReminders.instance.notificationsAllowed,
      builder: (BuildContext context, bool? allowed, Widget? _) {
        if (allowed != false) return const SizedBox.shrink();
        return Material(
          color: const Color(0xFFFFF4E5),
          child: SafeArea(
            bottom: false,
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
              child: Row(
                children: <Widget>[
                  const Icon(Icons.notifications_off_outlined, color: Color(0xFFB54708)),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          'Notifications are off',
                          style: TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF7A2E0E)),
                        ),
                        Text('Allow notifications to get reminders before your documents expire.', style: TextStyle(fontSize: 13, color: Color(0xFF7A2E0E))),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: kBrand, padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10)),
                    onPressed: _busy ? null : _allow,
                    child: Text(_busy ? 'Opening...' : 'Allow'),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
