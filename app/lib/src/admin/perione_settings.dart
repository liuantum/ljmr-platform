import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/widgets.dart';

/// One PeriOne lookup as shown to the admin: plain name, what it is used for, and what to test it with.
class _Service {
  const _Service(this.key, this.name, this.description, this.icon, this.sampleLabel, this.sample);
  final String key;
  final String name;
  final String description;
  final IconData icon;
  final String sampleLabel;
  final String sample;
}

const List<_Service> _services = <_Service>[
  _Service(
    'vehicledetailsbynumber',
    'Vehicle details (RC)',
    'Fills in a vehicle from its number when customers or staff add it, and checks vehicles against Vahan.',
    Icons.directions_car_outlined,
    'Vehicle number',
    'GJ12BT6533',
  ),
  _Service('vehicledetailsbychasisnumber', 'Vehicle details by chassis', 'Finds a vehicle from its chassis number.', Icons.qr_code_2, 'Chassis number', ''),
  _Service('echallan', 'e-Challan fines', 'Shows pending traffic fines for a vehicle.', Icons.receipt_long_outlined, 'Vehicle number', 'GJ12BT6533'),
  _Service('vahan_dl', 'Driving licence', 'Checks a driving licence.', Icons.badge_outlined, 'Licence number', ''),
  _Service('fastagByVehicle', 'FASTag by vehicle', 'FASTag details for a vehicle number.', Icons.toll_outlined, 'Vehicle number', 'GJ12BT6533'),
  _Service('fastagByVehicleOrTag', 'FASTag by vehicle or tag', 'FASTag details by vehicle number or tag ID.', Icons.toll_outlined, 'Vehicle number or tag ID', ''),
  _Service('getgst', 'GST details', 'Business details from a GSTIN.', Icons.storefront_outlined, 'GSTIN', ''),
  _Service('tollDetails', 'Toll plazas', 'Searches toll plazas.', Icons.signpost_outlined, 'Toll code, name or state', ''),
];

/// Settings > Integrations > PeriOne: account details once, then each lookup with an on/off switch and a test.
class PerioneSettingsPanel extends StatelessWidget {
  const PerioneSettingsPanel({super.key});

  @override
  Widget build(BuildContext context) {
    return Loader<Json>(
      load: () async => asMap(await ApiClient.instance.getMap('/api/settings/perione')),
      builder: (BuildContext context, Json data, Future<void> Function() reload) => _PerioneForm(data: data, reload: reload),
    );
  }
}

class _PerioneForm extends StatefulWidget {
  const _PerioneForm({required this.data, required this.reload});
  final Json data;
  final Future<void> Function() reload;

  @override
  State<_PerioneForm> createState() => _PerioneFormState();
}

class _PerioneFormState extends State<_PerioneForm> {
  final TextEditingController _clientId = TextEditingController();
  final TextEditingController _clientSecret = TextEditingController();
  final TextEditingController _email = TextEditingController();
  late String _environment = '${widget.data['environment'] ?? 'production'}';
  late final Map<String, Json> _state = <String, Json>{
    for (final Json s in asMaps(widget.data['services'])) '${s['key']}': Map<String, dynamic>.of(s),
  };
  late final Map<String, TextEditingController> _path = <String, TextEditingController>{
    for (final MapEntry<String, Json> e in _state.entries) e.key: TextEditingController(text: '${e.value['path'] ?? ''}'),
  };
  late final Map<String, TextEditingController> _field = <String, TextEditingController>{
    for (final MapEntry<String, Json> e in _state.entries) e.key: TextEditingController(text: '${e.value['field'] ?? ''}'),
  };
  late final Map<String, TextEditingController> _limit = <String, TextEditingController>{
    for (final MapEntry<String, Json> e in _state.entries) e.key: TextEditingController(text: '${e.value['daily_limit'] ?? 1000}'),
  };
  bool _busy = false;

  bool get _idSaved => widget.data['client_id_saved'] == true;
  bool get _secretSaved => widget.data['client_secret_saved'] == true;
  bool get _connected => _idSaved && _secretSaved;

  @override
  void dispose() {
    for (final TextEditingController c in <TextEditingController>[_clientId, _clientSecret, _email, ..._path.values, ..._field.values, ..._limit.values]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    final bool ok = await runAction(
      context,
      () => ApiClient.instance.patch('/api/settings/perione', <String, dynamic>{
        'environment': _environment,
        if (_clientId.text.trim().isNotEmpty) 'client_id': _clientId.text.trim(),
        if (_clientSecret.text.trim().isNotEmpty) 'client_secret': _clientSecret.text.trim(),
        if (_email.text.trim().isNotEmpty) 'email': _email.text.trim(),
        'services': <String, dynamic>{
          for (final String key in _state.keys)
            key: <String, dynamic>{
              'enabled': _state[key]!['enabled'] == true,
              'path': _path[key]!.text.trim(),
              'field': _field[key]!.text.trim(),
              'daily_limit': int.tryParse(_limit[key]!.text.trim()) ?? 1000,
            },
        },
      }),
      success: 'PeriOne settings saved.',
    );
    if (mounted) setState(() => _busy = false);
    if (ok) await widget.reload();
  }

  @override
  Widget build(BuildContext context) {
    final int on = _state.values.where((Json s) => s['enabled'] == true).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Panel(
          title: 'PeriOne (Vahan)',
          subtitle: 'Vehicle, licence and fine lookups from the government Vahan system.',
          actions: <Widget>[Pill(_connected ? Tone.good('Connected') : Tone.warn('Not set up'))],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const Text('1. Account', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              const Text('From your PeriOne VAHAN console. They are stored encrypted on the server.', style: TextStyle(color: kMuted, fontSize: 12)),
              const SizedBox(height: 12),
              TextField(
                controller: _clientId,
                decoration: inputStyle('Client ID', helper: _idSaved ? 'Saved. Leave blank to keep it.' : 'Starts with PVAHAN…'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _clientSecret,
                obscureText: true,
                decoration: inputStyle('Client secret', helper: _secretSaved ? 'Saved. Leave blank to keep it.' : 'Not saved yet.'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                decoration: inputStyle(
                  'Account email',
                  helper: widget.data['email_saved'] == true
                      ? 'Saved. Leave blank to keep it.'
                      : 'The email your PeriOne account is registered with. Sent with every lookup.',
                ),
              ),
              const SizedBox(height: 12),
              Select<String>(
                label: 'Environment',
                value: _environment,
                items: const <(String, String)>[('production', 'Production (api.perione.in)'), ('staging', 'Testing (staging.perione.in)')],
                onChanged: (String? v) => setState(() => _environment = v ?? _environment),
              ),
              const SizedBox(height: 20),
              Row(
                children: <Widget>[
                  const Expanded(child: Text('2. Lookups', style: TextStyle(fontWeight: FontWeight.w700))),
                  Text('$on on', style: const TextStyle(color: kMuted, fontSize: 12)),
                ],
              ),
              const SizedBox(height: 4),
              const Text('Switch on the lookups you use. Each call is charged by PeriOne; tests count too.', style: TextStyle(color: kMuted, fontSize: 12)),
              const SizedBox(height: 8),
              for (final _Service s in _services)
                if (_state.containsKey(s.key))
                  _ServiceTile(
                    service: s,
                    data: _state[s.key]!,
                    path: _path[s.key]!,
                    field: _field[s.key]!,
                    limit: _limit[s.key]!,
                    canTest: _connected,
                    onToggle: (bool v) => setState(() => _state[s.key]!['enabled'] = v),
                  ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  onPressed: _busy ? null : _save,
                  icon: const Icon(Icons.save_outlined),
                  label: const Text('Save PeriOne settings'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ServiceTile extends StatefulWidget {
  const _ServiceTile({
    required this.service,
    required this.data,
    required this.path,
    required this.field,
    required this.limit,
    required this.canTest,
    required this.onToggle,
  });
  final _Service service;
  final Json data;
  final TextEditingController path;
  final TextEditingController field;
  final TextEditingController limit;
  final bool canTest;
  final ValueChanged<bool> onToggle;

  @override
  State<_ServiceTile> createState() => _ServiceTileState();
}

class _ServiceTileState extends State<_ServiceTile> {
  late final TextEditingController _sample = TextEditingController(text: widget.service.sample);
  final TextEditingController _dob = TextEditingController();
  bool _open = false;
  bool _advanced = false;
  bool _testing = false;
  String? _error;
  Json? _fields;
  Object? _raw;
  bool _showRaw = false;

  @override
  void dispose() {
    _sample.dispose();
    _dob.dispose();
    super.dispose();
  }

  Future<void> _test() async {
    if (_sample.text.trim().isEmpty) {
      showMessage(context, 'Enter a ${widget.service.sampleLabel.toLowerCase()} to test with.');
      return;
    }
    setState(() {
      _testing = true;
      _error = null;
      _fields = null;
      _raw = null;
    });
    try {
      final Json r = asMap(
        await ApiClient.instance.post('/api/settings/perione/test', <String, dynamic>{
          'service': widget.service.key,
          'value': _sample.text.trim(),
          if (_dob.text.trim().isNotEmpty) 'dob': _dob.text.trim(),
        }),
      );
      _fields = asMap(r['fields']);
      _raw = r['raw'];
    } on ApiException catch (e) {
      _error = e.message;
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  static String _label(String key) {
    final String s = key.replaceAll('_', ' ');
    return s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';
  }

  @override
  Widget build(BuildContext context) {
    final bool enabled = widget.data['enabled'] == true;
    final int used = int.tryParse('${widget.data['calls_today'] ?? 0}') ?? 0;
    final String limit = '${widget.data['daily_limit'] ?? 0}';
    final Json shown = <String, dynamic>{
      for (final MapEntry<String, dynamic> e in (_fields ?? <String, dynamic>{}).entries)
        if (e.key != 'vahan_data' && e.value != null && '${e.value}'.trim().isNotEmpty) e.key: e.value,
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(border: Border.all(color: const Color(0xFFE4E7EC)), borderRadius: BorderRadius.circular(10)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => setState(() => _open = !_open),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
              child: Row(
                children: <Widget>[
                  Icon(widget.service.icon, color: enabled ? kBrand : kMuted),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(widget.service.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                        const SizedBox(height: 2),
                        Text(widget.service.description, style: const TextStyle(color: kMuted, fontSize: 12)),
                        const SizedBox(height: 2),
                        Text('$used of ${limit == '0' ? 'unlimited' : limit} calls today', style: const TextStyle(color: kMuted, fontSize: 11)),
                      ],
                    ),
                  ),
                  Icon(_open ? Icons.expand_less : Icons.expand_more, color: kMuted),
                  Switch(value: enabled, onChanged: widget.onToggle),
                ],
              ),
            ),
          ),
          if (_open)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  const Divider(height: 1),
                  const SizedBox(height: 12),
                  if (!widget.canTest)
                    const Notice('Save the Client ID and Client secret first, then test.')
                  else ...<Widget>[
                    TextField(controller: _sample, textCapitalization: TextCapitalization.characters, decoration: inputStyle(widget.service.sampleLabel)),
                    if (widget.service.key == 'vahan_dl') ...<Widget>[
                      const SizedBox(height: 12),
                      TextField(controller: _dob, decoration: inputStyle('Date of birth', helper: 'Day-month-year, for example 26-02-1993.')),
                    ],
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerRight,
                      child: OutlinedButton.icon(
                        onPressed: _testing ? null : _test,
                        icon: _testing ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.play_arrow),
                        label: Text(_testing ? 'Testing…' : 'Test'),
                      ),
                    ),
                    if (_error != null) ...<Widget>[const SizedBox(height: 8), Notice(_error!)],
                    if (_fields != null) ...<Widget>[
                      const SizedBox(height: 8),
                      Notice(shown.isEmpty ? 'PeriOne answered, but nothing matched the JMR fields. See the full reply below.' : 'Working. This is what JMR fills in:', success: shown.isNotEmpty),
                      for (final MapEntry<String, dynamic> e in shown.entries)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              SizedBox(width: 190, child: Text(_label(e.key), style: const TextStyle(color: kMuted, fontSize: 13))),
                              Expanded(child: Text('${e.value}', style: const TextStyle(fontSize: 13))),
                            ],
                          ),
                        ),
                      TextButton(onPressed: () => setState(() => _showRaw = !_showRaw), child: Text(_showRaw ? 'Hide full reply' : 'Show full reply')),
                      if (_showRaw)
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(color: const Color(0xFFF2F4F7), borderRadius: BorderRadius.circular(6)),
                          child: SelectableText(
                            const JsonEncoder.withIndent('  ').convert(_raw),
                            style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                          ),
                        ),
                    ],
                  ],
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => setState(() => _advanced = !_advanced),
                      icon: Icon(_advanced ? Icons.expand_less : Icons.expand_more),
                      label: const Text('Advanced'),
                    ),
                  ),
                  if (_advanced) ...<Widget>[
                    TextField(controller: widget.path, decoration: inputStyle('Path', helper: 'From the PeriOne VAHAN API reference, for example vahan/vehicleno.')),
                    const SizedBox(height: 12),
                    TextField(controller: widget.field, decoration: inputStyle('Input field name', helper: 'The JSON field PeriOne expects the value in.')),
                    const SizedBox(height: 12),
                    TextField(
                      controller: widget.limit,
                      keyboardType: TextInputType.number,
                      decoration: inputStyle('Daily call limit', helper: '0 means no limit. Protects your PeriOne balance.'),
                    ),
                    const SizedBox(height: 4),
                    const Text('Changes here apply after you press "Save PeriOne settings".', style: TextStyle(color: kMuted, fontSize: 12)),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}
