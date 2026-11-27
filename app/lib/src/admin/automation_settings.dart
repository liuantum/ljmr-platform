
import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/widgets.dart';

const SizedBox _gap = SizedBox(height: 12);

/// Settings > Alerts & security: when and how expiry alerts go out, plus sign-in and Vahan switches.
class AlertAutomationPanel extends StatelessWidget {
  const AlertAutomationPanel({super.key});

  @override
  Widget build(BuildContext context) {
    return Loader<Json>(
      load: () => ApiClient.instance.getMap('/api/settings/alerts'),
      builder: (BuildContext context, Json data, Future<void> Function() reload) => _AlertForm(data: data),
    );
  }
}

class _AlertForm extends StatefulWidget {
  const _AlertForm({required this.data});
  final Json data;

  @override
  State<_AlertForm> createState() => _AlertFormState();
}

class _AlertFormState extends State<_AlertForm> {
  late List<int> _days = (widget.data['thresholds'] as List<dynamic>? ?? <dynamic>[]).map((dynamic d) => int.tryParse('$d') ?? 0).toSet().toList()
    ..sort((int a, int b) => b.compareTo(a));
  late final Set<String> _channels = <String>{...(widget.data['channels'] as List<dynamic>? ?? <dynamic>[]).map((dynamic c) => '$c')};
  late final TextEditingController _time = TextEditingController(text: '${widget.data['sendTime'] ?? '09:00'}');
  late final TextEditingController _retention = TextEditingController(text: '${widget.data['retentionDays'] ?? 90}');
  final TextEditingController _newDay = TextEditingController();
  late bool _autoApprove = widget.data['auto_approve_matching_vahan'] == true;
  late bool _twoFactor = widget.data['two_factor_admin_staff'] == true;
  late final Set<String> _eventChannels = <String>{...(widget.data['event_alert_channels'] as List<dynamic>? ?? <dynamic>[]).map((dynamic c) => '$c')};
  late final bool _smsEnabled = asMap(widget.data['channel_status'])['sms'] == true;
  bool _busy = false;

  @override
  void dispose() {
    for (final TextEditingController c in <TextEditingController>[_time, _retention, _newDay]) {
      c.dispose();
    }
    super.dispose();
  }

  void _addDay() {
    final int? d = int.tryParse(_newDay.text.trim());
    if (d == null || d < 0 || d > 365) {
      showMessage(context, 'Enter a number of days from 0 to 365.');
      return;
    }
    setState(() {
      _days = <int>{..._days, d}.toList()..sort((int a, int b) => b.compareTo(a));
      _newDay.clear();
    });
    // Drop focus, or the web page keeps scrolling back to this field on every later redraw.
    FocusManager.instance.primaryFocus?.unfocus();
  }

  Future<void> _pickTime() async {
    final List<String> parts = _time.text.split(':');
    final TimeOfDay? t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: int.tryParse(parts.first) ?? 9, minute: parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0),
      helpText: 'Daily send time (India time)',
    );
    if (t != null) setState(() => _time.text = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}');
  }

  Future<void> _save() async {
    if (_days.isEmpty) {
      showMessage(context, 'Keep at least one reminder day.');
      return;
    }
    if (_twoFactor &&
        !await confirm(
          context,
          'Turn on two-step sign-in?',
          'Admins and staff will need a code sent to their mobile number every time they sign in. Accounts without a mobile number will not be able to sign in until one is added.',
          action: 'Turn on',
        )) {
      return;
    }
    if (!mounted) return;
    setState(() => _busy = true);
    await runAction(
      context,
      () => ApiClient.instance.patch('/api/settings/alerts', <String, dynamic>{
        'thresholds': _days,
        'channels': _channels.toList(),
        'send_time': _time.text.trim(),
        'retention_days': int.tryParse(_retention.text.trim()) ?? 90,
        'auto_approve_matching_vahan': _autoApprove,
        'two_factor_admin_staff': _twoFactor,
        'event_alert_channels': _eventChannels.toList(),
      }),
      success: 'Alert and security settings saved.',
    );
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Panel(
          title: 'Expiry alerts',
          subtitle:
              'Sent automatically once a day to owners of approved vehicles. Each vehicle, document and day is sent only once. '
              'The Android and iOS apps also show a reminder on the phone on these days, at this time.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const Text('Remind this many days before expiry', style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  for (final int d in _days)
                    InputChip(
                      label: Text(d == 0 ? 'On the day' : '$d day${d == 1 ? '' : 's'}'),
                      onDeleted: () => setState(() => _days.remove(d)),
                      deleteButtonTooltipMessage: 'Remove $d',
                    ),
                  SizedBox(
                    width: 150,
                    child: TextField(
                      controller: _newDay,
                      keyboardType: TextInputType.number,
                      decoration: inputStyle(
                        'Add day',
                        suffix: IconButton(tooltip: 'Add reminder day', icon: const Icon(Icons.add), onPressed: _addDay),
                      ),
                      onSubmitted: (_) => _addDay(),
                    ),
                  ),
                ],
              ),
              _gap,
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: <Widget>[
                  SizedBox(
                    width: 220,
                    child: TextField(
                      controller: _time,
                      readOnly: true,
                      onTap: _pickTime,
                      decoration: inputStyle('Daily send time (India time)', suffix: const Icon(Icons.schedule)),
                    ),
                  ),
                  SizedBox(
                    width: 220,
                    child: TextField(
                      controller: _retention,
                      keyboardType: TextInputType.number,
                      decoration: inputStyle('Keep message logs (days)', helper: '7 to 3650'),
                    ),
                  ),
                ],
              ),
              _gap,
              const Text('Send by', style: TextStyle(fontWeight: FontWeight.w600)),
              Wrap(
                spacing: 8,
                children: <Widget>[
                  for (final (String, String) c in <(String, String)>[('whatsapp', 'WhatsApp'), if (_smsEnabled) ('sms', 'SMS'), ('email', 'Email')])
                    FilterChip(
                      label: Text(c.$2),
                      selected: _channels.contains(c.$1),
                      onSelected: (bool on) => setState(() => on ? _channels.add(c.$1) : _channels.remove(c.$1)),
                    ),
                ],
              ),
              const Text('A channel also has to be switched on under Messaging.', style: TextStyle(color: kMuted, fontSize: 12)),
            ],
          ),
        ),
        Panel(
          title: 'Instant alerts',
          subtitle:
              'Also message the customer straight away when their vehicle is approved, a payment is confirmed or a document is renewed. '
              'These always appear in the app\'s Notifications inbox.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Wrap(
                spacing: 8,
                children: <Widget>[
                  for (final (String, String) c in <(String, String)>[if (_smsEnabled) ('sms', 'SMS'), ('email', 'Email')])
                    FilterChip(
                      label: Text(c.$2),
                      selected: _eventChannels.contains(c.$1),
                      onSelected: (bool on) => setState(() => on ? _eventChannels.add(c.$1) : _eventChannels.remove(c.$1)),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              const Text(
                'SMS is charged per message, and your SMS provider may need a DLT-registered template for these messages. '
                'WhatsApp is not offered because it only sends approved templates.',
                style: TextStyle(color: kMuted, fontSize: 12),
              ),
            ],
          ),
        ),
        Panel(
          title: 'Sign-in and verification',
          subtitle: 'WhatsApp template names, including the OTP template, are set under Messaging > WhatsApp (BhashSMS).',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Two-step sign-in for admins and staff'),
                subtitle: const Text('A 6-digit code is sent to their mobile number at every sign-in.'),
                value: _twoFactor,
                onChanged: (bool v) => setState(() => _twoFactor = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Auto-approve vehicles that match Vahan'),
                subtitle: const Text('New vehicles whose details all match PeriOne Vahan are approved without review.'),
                value: _autoApprove,
                onChanged: (bool v) => setState(() => _autoApprove = v),
              ),
            ],
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(onPressed: _busy ? null : _save, icon: const Icon(Icons.save_outlined), label: const Text('Save alert & security settings')),
        ),
        const SizedBox(height: 16),
      ],
    );
  }
}
