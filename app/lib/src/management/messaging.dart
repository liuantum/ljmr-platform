import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/session.dart';
import '../core/widgets.dart';

const List<(String, String)> kChannels = <(String, String)>[('sms', 'SMS'), ('whatsapp', 'WhatsApp'), ('email', 'Email')];

/// Sends one message through a configured channel. Staff can only message customers of their vehicles.
Future<void> showSendMessageDialog(BuildContext context, {String destination = '', String message = '', String channel = 'sms'}) async {
  await showDialog<void>(
    context: context,
    builder: (_) => _SendDialog(destination: destination, message: message, channel: channel),
  );
}

class _SendDialog extends StatefulWidget {
  const _SendDialog({required this.destination, required this.message, required this.channel});
  final String destination;
  final String message;
  final String channel;

  @override
  State<_SendDialog> createState() => _SendDialogState();
}

class _SendDialogState extends State<_SendDialog> {
  late final TextEditingController _to = TextEditingController(text: widget.destination);
  late final TextEditingController _body = TextEditingController(text: widget.message);
  late String _channel = widget.channel;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _to.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ApiClient.instance.post('/api/notifications/send', <String, dynamic>{
        'channel': _channel,
        'destination': _to.text.trim(),
        'message': _body.text.trim(),
      });
      if (mounted) {
        Navigator.of(context).pop();
        showMessage(context, 'Message sent.');
      }
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Send a message'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (_error != null) Notice(_error!),
              Select<String>(label: 'Channel', value: _channel, items: kChannels, onChanged: (String? v) => setState(() => _channel = v ?? _channel)),
              const SizedBox(height: 12),
              TextField(controller: _to, decoration: inputStyle(_channel == 'email' ? 'Email address' : 'Mobile number')),
              const SizedBox(height: 12),
              TextField(controller: _body, maxLines: 5, maxLength: 4000, decoration: inputStyle('Message')),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton.icon(onPressed: _busy ? null : _send, icon: const Icon(Icons.send), label: Text(_busy ? 'Sending...' : 'Send')),
      ],
    );
  }
}

/// Messaging page. Staff: send a message. Admin: send, broadcast to all customers, dispatch expiry alerts, and see the log.
class MessagingPage extends StatefulWidget {
  const MessagingPage({super.key, required this.account});
  final Account account;

  @override
  State<MessagingPage> createState() => _MessagingPageState();
}

class _MessagingPageState extends State<MessagingPage> {
  final TextEditingController _broadcast = TextEditingController();
  final TextEditingController _template = TextEditingController();
  final TextEditingController _params = TextEditingController();
  final TextEditingController _bulkMessage = TextEditingController(
    text: 'Dear {{owner_name}}, a document for {{vehicle_number}} needs renewal. Contact Lalitha JMR Transport Services.',
  );
  final TextEditingController _bulkTemplate = TextEditingController();
  String _broadcastChannel = 'sms';
  String _bulkChannel = 'whatsapp';
  String _bulkTarget = 'expiring';
  String _logChannel = '';
  String _logStatus = '';
  Json _alertSettings = <String, dynamic>{};
  bool _busy = false;
  int _reload = 0;

  @override
  void initState() {
    super.initState();
    if (widget.account.isAdmin) {
      ApiClient.instance
          .getMap('/api/settings/alerts')
          .then((Json s) {
            if (mounted) setState(() => _alertSettings = s);
          })
          .catchError((Object _) {});
    }
  }

  @override
  void dispose() {
    _broadcast.dispose();
    _template.dispose();
    _params.dispose();
    _bulkMessage.dispose();
    _bulkTemplate.dispose();
    super.dispose();
  }

  Future<void> _sendBroadcast() async {
    if (_broadcast.text.trim().isEmpty) return;
    if (!await confirm(
      context,
      'Send to all customers?',
      'This sends the message by ${kChannels.firstWhere(((String, String) c) => c.$1 == _broadcastChannel).$2} to every customer with a matching contact.',
      action: 'Send broadcast',
    )) {
      return;
    }
    if (!mounted) return;
    setState(() => _busy = true);
    await runAction(context, () async {
      final dynamic data = await ApiClient.instance.post('/api/notifications/broadcast', <String, dynamic>{
        'channel': _broadcastChannel,
        'message': _broadcast.text.trim(),
        if (_template.text.trim().isNotEmpty) 'template_name': _template.text.trim(),
        if (_params.text.trim().isNotEmpty) 'template_params': _params.text.trim(),
      });
      final Json r = asMap(data);
      if (mounted) showMessage(context, 'Broadcast finished: ${r['sent'] ?? 0} sent, ${r['failed'] ?? 0} failed.');
      _broadcast.clear();
    });
    if (mounted) {
      setState(() {
        _busy = false;
        _reload++;
      });
    }
  }

  /// Shows exactly what today's alert run would send, then sends it on confirmation.
  Future<void> _previewAlerts() async {
    setState(() => _busy = true);
    Json preview;
    try {
      preview = asMap(await ApiClient.instance.post('/api/alerts/preview', <String, dynamic>{}));
    } on ApiException catch (e) {
      if (mounted) {
        showMessage(context, e.message);
        setState(() => _busy = false);
      }
      return;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    final List<Json> items = <Json>[...asMaps(preview['individual_alerts']), ...asMaps(preview['fleet_tax_alerts'])];
    final List<String> channels = (preview['channels'] as List<dynamic>? ?? <dynamic>[]).map((dynamic c) => '$c').toList();
    final bool? send = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text(items.isEmpty ? 'Nothing to send' : '${items.length} alert${items.length == 1 ? '' : 's'} ready'),
        content: SizedBox(
          width: 760,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  channels.isEmpty
                      ? 'No alert channel is switched on. Turn on WhatsApp, SMS or email under Settings > Messaging and Settings > Alerts & security.'
                      : 'Channels: ${channels.map(_channelName).join(', ')}. Alerts already sent for the same vehicle, document and day are left out.',
                ),
                const SizedBox(height: 12),
                if (items.isNotEmpty)
                  RecordTable(
                    columns: const <String>['Vehicle', 'Owner', 'Document', 'Expires', 'Days', 'Channel', 'Template'],
                    rows: items
                        .take(300)
                        .map(
                          (Json a) => <Widget>[
                            Text(text(a['vehicleNumber']), style: TextStyle(fontWeight: a['isFleetGrouped'] == true ? FontWeight.w800 : FontWeight.w600)),
                            Text(text(a['ownerName'])),
                            Text(text(a['document'])),
                            Text(formatDate(a['expiresOn'])),
                            Pill(_bandTone(int.tryParse('${a['daysLeft']}') ?? 0)),
                            Text(_channelName('${a['channel'] ?? ''}')),
                            Text(text(a['templateName']), style: const TextStyle(fontSize: 12, color: kMuted)),
                          ],
                        )
                        .toList(),
                  ),
                if (items.length > 300) Text('…and ${items.length - 300} more.', style: const TextStyle(color: kMuted)),
              ],
            ),
          ),
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Close')),
          if (items.isNotEmpty) FilledButton.icon(onPressed: () => Navigator.of(ctx).pop(true), icon: const Icon(Icons.send), label: const Text('Send now')),
        ],
      ),
    );
    if (send != true || !mounted) return;
    setState(() => _busy = true);
    await runAction(context, () async {
      final Json stats = asMap(asMap(await ApiClient.instance.post('/api/alerts/dispatch', <String, dynamic>{}))['stats']);
      if (mounted) {
        showMessage(
          context,
          'Alerts sent: ${stats['sentReminders'] ?? 0}, failed: ${stats['failedReminders'] ?? 0}${(stats['fleetGroupedAlerts'] ?? 0) != 0 ? ', fleet tax groups: ${stats['fleetGroupedAlerts']}' : ''}.',
        );
      }
    });
    if (mounted) {
      setState(() {
        _busy = false;
        _reload++;
      });
    }
  }

  static String _channelName(String c) => <String, String>{'whatsapp': 'WhatsApp', 'sms': 'SMS', 'email': 'Email'}[c] ?? humanize(c);

  static Tone _bandTone(int days) {
    if (days <= 0) return Tone.bad('Expired');
    if (days <= 1) return Tone.bad('$days day');
    if (days <= 7) return Tone.warn('$days days');
    return Tone.neutral('$days days');
  }

  /// One-off reminder to a group of vehicles (expiring, expired or all), with a per-recipient result.
  Future<void> _bulkSend() async {
    final String target = <String, String>{
      'expiring': 'vehicles expiring in 30 days',
      'expired': 'vehicles with expired documents',
      'all': 'all approved vehicles (up to 500)',
    }[_bulkTarget]!;
    if (_bulkChannel == 'whatsapp' && _bulkTemplate.text.trim().isEmpty) {
      showMessage(context, 'Enter the approved WhatsApp template name.');
      return;
    }
    if (!await confirm(
      context,
      'Send to $target?',
      'Each owner gets one ${_bulkChannel == 'whatsapp' ? 'WhatsApp' : 'SMS'} message${widget.account.isAdmin ? '' : ' (only vehicles assigned to you)'}.'
          '${_bulkChannel == 'whatsapp' ? ' Owners who turned off WhatsApp reminders are skipped.' : ''}',
      action: 'Send',
    )) {
      return;
    }
    if (!mounted) return;
    setState(() => _busy = true);
    Json? result;
    await runAction(context, () async {
      result = asMap(
        await ApiClient.instance.post('/api/alerts/bulk-send', <String, dynamic>{
          'channel': _bulkChannel,
          'target': _bulkTarget,
          'custom_message': _bulkMessage.text.trim(),
          if (_bulkTemplate.text.trim().isNotEmpty) 'template_name': _bulkTemplate.text.trim(),
        }),
      );
    });
    if (!mounted) return;
    setState(() {
      _busy = false;
      _reload++;
    });
    final Json? r = result;
    if (r == null) return;
    final List<Json> rows = asMaps(r['results']);
    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text('Sent ${r['sent'] ?? 0} of ${r['total'] ?? 0}'),
        content: SizedBox(
          width: 640,
          child: SingleChildScrollView(
            child: rows.isEmpty
                ? const Text('No vehicles matched.')
                : RecordTable(
                    columns: const <String>['Vehicle', 'To', 'Result'],
                    rows: rows
                        .map(
                          (Json x) => <Widget>[
                            Text(text(x['vehicle_number'])),
                            Text(text(x['destination'])),
                            x['status'] == 'sent'
                                ? Pill(Tone.good('Sent'))
                                : Tooltip(
                                    message: text(x['error']),
                                    child: Pill(x['status'] == 'skipped' ? Tone.neutral('Skipped: ${text(x['error'])}') : Tone.bad('Failed')),
                                  ),
                          ],
                        )
                        .toList(),
                  ),
          ),
        ),
        actions: <Widget>[TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Close'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool admin = widget.account.isAdmin;
    return PageBody(
      children: <Widget>[
        PageTitle(
          'Messaging',
          subtitle: admin ? 'Send messages, broadcasts and expiry alerts. Channels are set up in Settings.' : 'Message customers connected to your vehicles.',
        ),
        Panel(
          title: 'Send one message',
          actions: <Widget>[
            FilledButton.icon(onPressed: () => showSendMessageDialog(context), icon: const Icon(Icons.edit_outlined), label: const Text('New message')),
          ],
          child: const Text('Use SMS or WhatsApp with a mobile number, or email with an address.'),
        ),
        if (admin) ...<Widget>[
          Panel(
            title: 'Broadcast to all customers',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                SizedBox(
                  width: 240,
                  child: Select<String>(
                    label: 'Channel',
                    value: _broadcastChannel,
                    items: kChannels,
                    onChanged: (String? v) => setState(() => _broadcastChannel = v ?? 'sms'),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(controller: _broadcast, maxLines: 4, maxLength: 4000, decoration: inputStyle('Message')),
                if (_broadcastChannel == 'whatsapp') ...<Widget>[
                  TextField(
                    controller: _template,
                    decoration: inputStyle('Approved WhatsApp template name', helper: 'Required when WhatsApp goes through BhashSMS.'),
                  ),
                  const SizedBox(height: 12),
                  TextField(controller: _params, decoration: inputStyle('Template parameters (comma separated, optional)')),
                  const SizedBox(height: 12),
                ],
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton.icon(
                    onPressed: _busy ? null : _sendBroadcast,
                    icon: const Icon(Icons.campaign_outlined),
                    label: const Text('Send broadcast'),
                  ),
                ),
              ],
            ),
          ),
          Panel(
            title: 'Automatic expiry alerts',
            subtitle: _alertSettings.isEmpty
                ? 'Sent automatically once a day. Change the schedule under Settings > Alerts & security.'
                : 'Sent automatically every day at ${_alertSettings['sendTime'] ?? '09:00'} (India time), '
                      '${(_alertSettings['thresholds'] as List<dynamic>? ?? <dynamic>[]).join(', ')} days before expiry, by '
                      '${(_alertSettings['channels'] as List<dynamic>? ?? <dynamic>[]).map((dynamic c) => _channelName('$c')).join(', ')}. '
                      'Change this under Settings > Alerts & security.',
            child: Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.tonalIcon(
                onPressed: _busy ? null : _previewAlerts,
                icon: const Icon(Icons.preview_outlined),
                label: const Text('Preview and send now'),
              ),
            ),
          ),
        ],
        Panel(
          title: 'Bulk reminder',
          subtitle: admin ? 'One message to a group of vehicle owners.' : 'One message to owners of vehicles assigned to you.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: <Widget>[
                  SizedBox(
                    width: 260,
                    child: Select<String>(
                      label: 'Send to',
                      value: _bulkTarget,
                      items: <(String, String)>[
                        ('expiring', 'Expiring in 30 days'),
                        ('expired', 'Expired documents'),
                        if (admin) ('all', 'All approved vehicles'),
                      ],
                      onChanged: (String? v) => setState(() => _bulkTarget = v ?? _bulkTarget),
                    ),
                  ),
                  SizedBox(
                    width: 200,
                    child: Select<String>(
                      label: 'Channel',
                      value: _bulkChannel,
                      items: const <(String, String)>[('whatsapp', 'WhatsApp'), ('sms', 'SMS')],
                      onChanged: (String? v) => setState(() => _bulkChannel = v ?? _bulkChannel),
                    ),
                  ),
                  if (_bulkChannel == 'whatsapp')
                    SizedBox(
                      width: 260,
                      child: TextField(controller: _bulkTemplate, decoration: inputStyle('Approved WhatsApp template name')),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _bulkMessage,
                maxLines: 3,
                maxLength: 1000,
                decoration: inputStyle('Message', helper: 'Placeholders: {{owner_name}}, {{vehicle_number}}'),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(onPressed: _busy ? null : _bulkSend, icon: const Icon(Icons.send_outlined), label: const Text('Send bulk reminder')),
              ),
            ],
          ),
        ),
        Loader<List<Json>>(
          reloadKey: _reload,
          load: () => ApiClient.instance.items('/api/messages'),
          builder: (BuildContext context, List<Json> all, Future<void> Function() reload) {
            final List<Json> items = all
                .where((Json m) => (_logChannel.isEmpty || m['channel'] == _logChannel) && (_logStatus.isEmpty || m['status'] == _logStatus))
                .toList();
            return Panel(
              title: 'Recent messages',
              actions: <Widget>[
                SizedBox(
                  width: 160,
                  child: Select<String>(
                    label: 'Channel',
                    value: _logChannel,
                    items: const <(String, String)>[('', 'All'), ('whatsapp', 'WhatsApp'), ('sms', 'SMS'), ('email', 'Email')],
                    onChanged: (String? v) => setState(() => _logChannel = v ?? ''),
                  ),
                ),
                SizedBox(
                  width: 160,
                  child: Select<String>(
                    label: 'Status',
                    value: _logStatus,
                    items: const <(String, String)>[('', 'All'), ('sent', 'Sent'), ('failed', 'Failed'), ('queued', 'Queued')],
                    onChanged: (String? v) => setState(() => _logStatus = v ?? ''),
                  ),
                ),
              ],
              child: items.isEmpty
                  ? const EmptyState('No messages sent yet.', icon: Icons.forum_outlined)
                  : RecordTable(
                      columns: const <String>['Sent', 'Channel', 'To', 'Message', 'Status'],
                      rows: items
                          .map(
                            (Json m) => <Widget>[
                              Text(formatDateTime(m['created_at'])),
                              Text(_channelName('${m['channel'] ?? ''}')),
                              Text(text(m['destination'])),
                              SizedBox(width: 320, child: Text(text(m['message']), maxLines: 2, overflow: TextOverflow.ellipsis)),
                              Pill(statusTone(m['status'])),
                            ],
                          )
                          .toList(),
                    ),
            );
          },
        ),
      ],
    );
  }
}
