import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/format.dart';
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
  static const List<(String, String, String)> _bands = <(String, String, String)>[
    ('expired', 'Expired', 'Sent on the expiry day and after'),
    ('critical', 'Critical', '0–1 days left'),
    ('urgent', 'Urgent', '2–7 days left'),
    ('warning', 'Warning', '8 days or more'),
    ('test', 'Test message', 'Used by "Send test WhatsApp"'),
  ];

  late List<int> _days = (widget.data['thresholds'] as List<dynamic>? ?? <dynamic>[]).map((dynamic d) => int.tryParse('$d') ?? 0).toSet().toList()
    ..sort((int a, int b) => b.compareTo(a));
  late final Set<String> _channels = <String>{...(widget.data['channels'] as List<dynamic>? ?? <dynamic>[]).map((dynamic c) => '$c')};
  late final Map<String, TextEditingController> _templates = <String, TextEditingController>{
    for (final (String, String, String) b in _bands) b.$1: TextEditingController(text: '${asMap(widget.data['templateMap'])[b.$1] ?? ''}'),
  };
  late final TextEditingController _time = TextEditingController(text: '${widget.data['sendTime'] ?? '09:00'}');
  late final TextEditingController _retention = TextEditingController(text: '${widget.data['retentionDays'] ?? 90}');
  late final TextEditingController _otpTemplate = TextEditingController(text: '${widget.data['otp_whatsapp_template'] ?? ''}');
  final TextEditingController _newDay = TextEditingController();
  late bool _autoApprove = widget.data['auto_approve_matching_vahan'] == true;
  late bool _twoFactor = widget.data['two_factor_admin_staff'] == true;
  late final Set<String> _eventChannels = <String>{...(widget.data['event_alert_channels'] as List<dynamic>? ?? <dynamic>[]).map((dynamic c) => '$c')};
  bool _busy = false;

  @override
  void dispose() {
    for (final TextEditingController c in <TextEditingController>[..._templates.values, _time, _retention, _otpTemplate, _newDay]) {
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
        'template_map': <String, String>{for (final MapEntry<String, TextEditingController> e in _templates.entries) e.key: e.value.text.trim()},
        'send_time': _time.text.trim(),
        'retention_days': int.tryParse(_retention.text.trim()) ?? 90,
        'auto_approve_matching_vahan': _autoApprove,
        'two_factor_admin_staff': _twoFactor,
        'otp_whatsapp_template': _otpTemplate.text.trim(),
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
                  for (final (String, String) c in const <(String, String)>[('whatsapp', 'WhatsApp'), ('sms', 'SMS'), ('email', 'Email')])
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
                  for (final (String, String) c in const <(String, String)>[('sms', 'SMS'), ('email', 'Email')])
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
          title: 'WhatsApp template names',
          subtitle:
              'Approved template names in your WhatsApp provider, one per urgency band. Names saved on the WhatsApp channel under Messaging take priority.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              for (final (String, String, String) b in _bands) ...<Widget>[
                TextField(
                  controller: _templates[b.$1],
                  decoration: inputStyle('${b.$2} template', helper: b.$3),
                ),
                _gap,
              ],
            ],
          ),
        ),
        Panel(
          title: 'Sign-in and verification',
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
              _gap,
              TextField(
                controller: _otpTemplate,
                decoration: inputStyle('WhatsApp OTP template', helper: 'An approved AUTHENTICATION template. Leave empty to send sign-in codes by SMS.'),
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

/// Sends a test email or WhatsApp message through the saved channel settings.
class TestMessagesPanel extends StatefulWidget {
  const TestMessagesPanel({super.key});

  @override
  State<TestMessagesPanel> createState() => _TestMessagesPanelState();
}

class _TestMessagesPanelState extends State<TestMessagesPanel> {
  final TextEditingController _email = TextEditingController();
  final TextEditingController _phone = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _email.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _send(String channel) async {
    final String to = (channel == 'email' ? _email : _phone).text.trim();
    if (channel == 'whatsapp' && to.replaceAll(RegExp(r'\D'), '').length < 10) {
      showMessage(context, 'Enter the mobile number to send the test WhatsApp to.');
      return;
    }
    setState(() => _busy = true);
    await runAction(context, () async {
      final Json r = asMap(await ApiClient.instance.post('/api/settings/notifications/$channel/test', <String, dynamic>{if (to.isNotEmpty) 'destination': to}));
      if (mounted) showMessage(context, '${r['message'] ?? 'Sent.'}');
    });
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Panel(
      title: 'Send a test message',
      subtitle: 'Checks the saved email and WhatsApp settings by sending one real message.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: TextField(controller: _email, keyboardType: TextInputType.emailAddress, decoration: inputStyle('Email (blank = your own)')),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(onPressed: _busy ? null : () => _send('email'), icon: const Icon(Icons.mail_outline), label: const Text('Send test email')),
            ],
          ),
          _gap,
          Row(
            children: <Widget>[
              Expanded(
                child: TextField(controller: _phone, keyboardType: TextInputType.phone, decoration: inputStyle('WhatsApp number')),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: _busy ? null : () => _send('whatsapp'),
                icon: const Icon(Icons.chat_outlined),
                label: const Text('Send test WhatsApp'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Settings > Integrations: the individual PeriOne Vahan APIs (paths, field maps, limits) with a live test.
/// Base URL and credentials stay in the "PeriOne Vahan" panel above.
class PerioneApisPanel extends StatelessWidget {
  const PerioneApisPanel({super.key});

  @override
  Widget build(BuildContext context) {
    return Panel(
      title: 'PeriOne APIs',
      subtitle: 'Turn on each lookup you use, set its path and how its response maps to JMR fields, then test it with a sample value.',
      child: Loader<List<Json>>(
        load: () => ApiClient.instance.items('/api/settings/integrations/perione/apis'),
        builder: (BuildContext context, List<Json> apis, Future<void> Function() reload) => Column(
          children: apis.map((Json a) => _PerioneApiCard(key: ValueKey<String>('${a['api_key']}'), data: a)).toList(),
        ),
      ),
    );
  }
}

class _PerioneApiCard extends StatefulWidget {
  const _PerioneApiCard({super.key, required this.data});
  final Json data;

  @override
  State<_PerioneApiCard> createState() => _PerioneApiCardState();
}

class _PerioneApiCardState extends State<_PerioneApiCard> {
  static const JsonEncoder _pretty = JsonEncoder.withIndent('  ');
  late Json _d = widget.data;
  late bool _enabled = _d['enabled'] == true;
  late String _method = '${_d['http_method'] ?? 'POST'}';
  late String _location = '${_d['param_location'] ?? 'body'}';
  late final TextEditingController _path = TextEditingController(text: '${_d['endpoint_path'] ?? ''}');
  late final TextEditingController _param = TextEditingController(text: '${_d['param_name'] ?? ''}');
  late final TextEditingController _root = TextEditingController(text: '${_d['response_root'] ?? ''}');
  late final TextEditingController _map = TextEditingController(text: _pretty.convert(_d['field_map'] ?? <String, dynamic>{}));
  late final TextEditingController _extra = TextEditingController(text: _pretty.convert(_d['request_params'] ?? <String, dynamic>{}));
  late final TextEditingController _limit = TextEditingController(text: '${_d['daily_limit'] ?? 1000}');
  late final TextEditingController _cost = TextEditingController(text: '${_d['cost_per_call'] ?? 0}');
  late final TextEditingController _timeout = TextEditingController(text: '${_d['timeout_ms'] ?? 15000}');
  final TextEditingController _sample = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    for (final TextEditingController c in <TextEditingController>[_path, _param, _root, _map, _extra, _limit, _cost, _timeout, _sample]) {
      c.dispose();
    }
    super.dispose();
  }

  Json? _parseObject(TextEditingController c, String label) {
    try {
      final dynamic v = jsonDecode(c.text.trim().isEmpty ? '{}' : c.text);
      if (v is Map) return Map<String, dynamic>.from(v);
    } catch (_) {
      // Reported below.
    }
    showMessage(context, '$label must be a JSON object, for example {"owner_name": "rcOwnerName"}.');
    return null;
  }

  Future<void> _save() async {
    final Json? map = _parseObject(_map, 'Field map');
    final Json? extra = map == null ? null : _parseObject(_extra, 'Extra parameters');
    if (map == null || extra == null) return;
    setState(() => _busy = true);
    await runAction(context, () async {
      final Json r = asMap(
        await ApiClient.instance.patch('/api/settings/integrations/perione/apis/${_d['api_key']}', <String, dynamic>{
          'enabled': _enabled,
          'endpoint_path': _path.text.trim().replaceFirst(RegExp(r'^/+'), ''),
          'http_method': _method,
          'param_name': _param.text.trim(),
          'param_location': _location,
          'response_root': _root.text.trim(),
          'field_map': map,
          'request_params': extra,
          'daily_limit': int.tryParse(_limit.text.trim()) ?? 1000,
          'cost_per_call': double.tryParse(_cost.text.trim()) ?? 0,
          'timeout_ms': int.tryParse(_timeout.text.trim()) ?? 15000,
        }),
      );
      if (mounted) setState(() => _d = asMap(r['item']));
    }, success: '${_d['display_name']} saved.');
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _test() async {
    if (_sample.text.trim().isEmpty) {
      showMessage(context, 'Enter a sample value to test with.');
      return;
    }
    setState(() => _busy = true);
    try {
      final Json r = asMap(
        await ApiClient.instance.post('/api/settings/integrations/perione/test', <String, dynamic>{
          'api_key': _d['api_key'],
          'sample_value': _sample.text.trim(),
        }),
      );
      if (!mounted) return;
      final Json mapped = asMap(r['mapped']);
      final String raw = _pretty.convert(r['raw']);
      await showDialog<void>(
        context: context,
        builder: (BuildContext ctx) => AlertDialog(
          title: Text('${_d['display_name']}: test result'),
          content: SizedBox(
            width: 640,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text('Mapped fields (${mapped.length})', style: const TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  if (mapped.isEmpty)
                    const Text('Nothing mapped. Check the response root and field map against the raw response below.', style: TextStyle(color: kMuted))
                  else
                    Wrap(children: mapped.entries.map((MapEntry<String, dynamic> e) => Field(e.key, text(e.value), width: 200)).toList()),
                  const Divider(height: 24),
                  const Text('Raw response', style: TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: const Color(0xFFF2F4F7), borderRadius: BorderRadius.circular(8)),
                    child: SelectableText(
                      raw.length > 20000 ? '${raw.substring(0, 20000)}\n…' : raw,
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: <Widget>[TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Close'))],
        ),
      );
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final int used = int.tryParse('${_d['calls_today'] ?? 0}') ?? 0;
    final int limit = int.tryParse('${_d['daily_limit'] ?? 0}') ?? 0;
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: Color(0xFFEAECF0)),
      ),
      child: ExpansionTile(
        shape: const Border(),
        title: Text(text(_d['display_name']), style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(
          '${_d['api_key']} · ${limit > 0 ? '$used / $limit calls today' : '$used calls today, no limit'}'
          '${_d['last_call_at'] != null ? ' · last ${formatDateTime(_d['last_call_at'])}' : ''}',
        ),
        trailing: Pill(_enabled ? Tone.good('On') : Tone.neutral('Off')),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: <Widget>[
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Enabled'), value: _enabled, onChanged: (bool v) => setState(() => _enabled = v)),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: <Widget>[
              SizedBox(
                width: 300,
                child: TextField(controller: _path, decoration: inputStyle('Path (relative to base URL)')),
              ),
              SizedBox(
                width: 130,
                child: Select<String>(
                  label: 'Method',
                  value: _method,
                  items: const <(String, String)>[('POST', 'POST'), ('GET', 'GET')],
                  onChanged: (String? v) => setState(() => _method = v ?? _method),
                ),
              ),
              SizedBox(
                width: 200,
                child: TextField(controller: _param, decoration: inputStyle('Input field name')),
              ),
              SizedBox(
                width: 160,
                child: Select<String>(
                  label: 'Send input in',
                  value: _location,
                  items: const <(String, String)>[('body', 'JSON body'), ('query', 'URL query')],
                  onChanged: (String? v) => setState(() => _location = v ?? _location),
                ),
              ),
              SizedBox(
                width: 220,
                child: TextField(controller: _root, decoration: inputStyle('Response root (e.g. data.result)')),
              ),
              SizedBox(
                width: 130,
                child: TextField(controller: _limit, keyboardType: TextInputType.number, decoration: inputStyle('Daily limit')),
              ),
              SizedBox(
                width: 130,
                child: TextField(controller: _cost, keyboardType: TextInputType.number, decoration: inputStyle('Cost per call ₹')),
              ),
              SizedBox(
                width: 130,
                child: TextField(controller: _timeout, keyboardType: TextInputType.number, decoration: inputStyle('Timeout (ms)')),
              ),
            ],
          ),
          _gap,
          TextField(
            controller: _map,
            maxLines: 8,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            decoration: inputStyle('Field map (JMR field → path in the response)'),
          ),
          _gap,
          TextField(
            controller: _extra,
            maxLines: 3,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            decoration: inputStyle('Extra request parameters (JSON)'),
          ),
          _gap,
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              SizedBox(
                width: 220,
                child: TextField(controller: _sample, decoration: inputStyle('Sample value to test')),
              ),
              OutlinedButton.icon(onPressed: _busy ? null : _test, icon: const Icon(Icons.play_arrow_outlined), label: const Text('Test (paid call)')),
              FilledButton(onPressed: _busy ? null : _save, child: const Text('Save')),
            ],
          ),
        ],
      ),
    );
  }
}
