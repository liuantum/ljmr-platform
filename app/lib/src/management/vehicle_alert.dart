import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/widgets.dart';

/// Sends one expiry alert for a vehicle right now, by WhatsApp or SMS, to the owner's number,
/// the alternate number, or any other mobile number (a driver, fleet manager or family member).
/// Returns true when an alert was sent.
Future<bool> showVehicleAlertDialog(BuildContext context, {required String vehicleId}) async {
  final bool? sent = await showDialog<bool>(context: context, builder: (_) => _VehicleAlertDialog(vehicleId: vehicleId));
  return sent == true;
}

class _VehicleAlertDialog extends StatefulWidget {
  const _VehicleAlertDialog({required this.vehicleId});
  final String vehicleId;

  @override
  State<_VehicleAlertDialog> createState() => _VehicleAlertDialogState();
}

class _VehicleAlertDialogState extends State<_VehicleAlertDialog> {
  Json? _options;
  String? _loadError;
  String? _error;
  bool _sending = false;
  String? _document;
  String _channel = 'whatsapp';
  String _phone = 'primary';
  final TextEditingController _other = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _other.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final Json o = await ApiClient.instance.getMap('/api/vehicles/${widget.vehicleId}/alert-options');
      final List<Json> docs = asMaps(o['documents']);
      final List<String> channels = (o['channels'] as List<dynamic>? ?? <dynamic>[]).map((dynamic c) => '$c').toList();
      final Json phones = asMap(o['phones']);
      setState(() {
        _options = o;
        _document = docs.isEmpty ? null : '${docs.first['key']}';
        if (channels.isNotEmpty && !channels.contains(_channel)) _channel = channels.first;
        if ('${phones['primary'] ?? ''}'.isEmpty) _phone = '${phones['alternate'] ?? ''}'.isNotEmpty ? 'alternate' : 'other';
      });
    } on ApiException catch (e) {
      setState(() => _loadError = e.message);
    }
  }

  Future<void> _send() async {
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final Json r = asMap(
        await ApiClient.instance.post('/api/vehicles/${widget.vehicleId}/send-alert', <String, dynamic>{
          'channel': _channel,
          'phone': _phone,
          'document_key': ?_document,
          if (_phone == 'other') 'other_phone': _other.text.trim(),
        }),
      );
      if (!mounted) return;
      showMessage(context, '${text(r['document'])} alert sent by ${_channel == 'sms' ? 'SMS' : 'WhatsApp'} to ${text(r['destination'])}.');
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  /// One selectable row (used like a radio button).
  Widget _choice({required bool selected, required VoidCallback? onTap, required String title, required String subtitle, Widget? trailing}) {
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      enabled: onTap != null,
      onTap: onTap,
      leading: Icon(selected ? Icons.radio_button_checked : Icons.radio_button_unchecked, color: selected ? const Color(0xFF16A34A) : kMuted),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: trailing,
    );
  }

  Tone _docTone(Json d) {
    final int days = int.tryParse('${d['days_left']}') ?? 0;
    if (days < 0) return Tone.bad('Expired ${-days}d ago');
    if (days <= 30) return Tone.warn(days == 0 ? 'Expires today' : '$days days left');
    return Tone.good('Valid');
  }

  @override
  Widget build(BuildContext context) {
    final Json? o = _options;
    final List<Json> docs = o == null ? <Json>[] : asMaps(o['documents']);
    final List<String> channels = o == null ? <String>[] : (o['channels'] as List<dynamic>? ?? <dynamic>[]).map((dynamic c) => '$c').toList();
    final Json phones = o == null ? <String, dynamic>{} : asMap(o['phones']);
    final String primary = '${phones['primary'] ?? ''}', alternate = '${phones['alternate'] ?? ''}';

    return AlertDialog(
      title: Row(
        children: <Widget>[
          const Icon(Icons.campaign_outlined, color: Color(0xFF16A34A)),
          const SizedBox(width: 8),
          Expanded(child: Text(o == null ? 'Send alert' : 'Send alert · ${text(o['vehicle_number'])}')),
        ],
      ),
      content: SizedBox(
        width: 480,
        child: _loadError != null
            ? Text(_loadError!)
            : o == null
            ? const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(text(o['owner_name']), style: const TextStyle(color: kMuted)),
                    const SizedBox(height: 12),
                    if (channels.isEmpty)
                      const Notice('WhatsApp and SMS are both switched off. Turn one on under Settings > Messaging to send alerts.')
                    else if (docs.isEmpty)
                      const Notice('This vehicle has no document dates on file to alert about.')
                    else ...<Widget>[
                      const Text('Document', style: TextStyle(fontWeight: FontWeight.w700)),
                      for (final Json d in docs)
                        _choice(
                          selected: _document == '${d['key']}',
                          onTap: () => setState(() => _document = '${d['key']}'),
                          title: text(d['name']),
                          subtitle: 'Expiry ${formatDate(d['expires_on'])}',
                          trailing: Pill(_docTone(d)),
                        ),
                      const SizedBox(height: 8),
                      const Text('Send by', style: TextStyle(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 6),
                      SegmentedButton<String>(
                        segments: <ButtonSegment<String>>[
                          for (final String c in channels) ButtonSegment<String>(value: c, label: Text(c == 'sms' ? 'SMS' : 'WhatsApp')),
                        ],
                        selected: <String>{_channel},
                        onSelectionChanged: (Set<String> s) => setState(() => _channel = s.first),
                      ),
                      const SizedBox(height: 12),
                      const Text('Send to', style: TextStyle(fontWeight: FontWeight.w700)),
                      _choice(
                        selected: _phone == 'primary',
                        onTap: primary.isEmpty ? null : () => setState(() => _phone = 'primary'),
                        title: 'Owner number',
                        subtitle: primary.isEmpty ? 'Not on file' : primary,
                      ),
                      _choice(
                        selected: _phone == 'alternate',
                        onTap: alternate.isEmpty ? null : () => setState(() => _phone = 'alternate'),
                        title: 'Alternate number',
                        subtitle: alternate.isEmpty ? 'Not on file' : alternate,
                      ),
                      _choice(
                        selected: _phone == 'other',
                        onTap: () => setState(() => _phone = 'other'),
                        title: 'Another number',
                        subtitle: 'Driver, fleet manager or family member',
                      ),
                      if (_phone == 'other')
                        TextField(
                          controller: _other,
                          keyboardType: TextInputType.phone,
                          maxLength: 13,
                          decoration: inputStyle('Mobile number (10 digits)'),
                        ),
                      if (o['whatsapp_opt_in'] == false && _channel == 'whatsapp')
                        const Padding(
                          padding: EdgeInsets.only(top: 8),
                          child: Text('The customer turned WhatsApp reminders off. Prefer SMS unless they asked for this.', style: TextStyle(color: Color(0xFFB54708), fontSize: 12)),
                        ),
                    ],
                    if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Notice(_error!)),
                  ],
                ),
              ),
      ),
      actions: <Widget>[
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFF16A34A)),
          onPressed: _sending || o == null || channels.isEmpty || docs.isEmpty ? null : _send,
          icon: _sending
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Icon(Icons.send, size: 18),
          label: const Text('Send now'),
        ),
      ],
    );
  }
}
