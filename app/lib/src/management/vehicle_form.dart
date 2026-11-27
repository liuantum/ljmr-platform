import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/rc_fields.dart';
import '../core/session.dart';
import '../core/widgets.dart';
import 'licence_lookup.dart';
import 'vehicle_lookup.dart';

/// Add or edit a vehicle (admin and staff). Pass [existing] to edit.
/// Fields: owner contact, the 27 Vahan RC fields (filled by "Fill from Vahan"), and optional extra dates.
class VehicleFormScreen extends StatefulWidget {
  const VehicleFormScreen({super.key, required this.account, this.existing, this.staff = const <Json>[]});
  final Account account;
  final Json? existing;
  final List<Json> staff;

  @override
  State<VehicleFormScreen> createState() => _VehicleFormScreenState();
}

class _VehicleFormScreenState extends State<VehicleFormScreen> {
  static const List<(String, String)> _ownerFields = <(String, String)>[
    ('owner_name', 'Owner name *'),
    ('owner_phone', 'Mobile number *'),
    ('alternate_phone', 'Alternate mobile'),
    ('driving_license', 'Driving licence number'),
  ];

  /// RC fields edited as text (the registration number is the plate field above).
  static final List<RcField> _textRc = kRcFields.where((RcField f) => f.key != 'vehicle_number' && f.kind != RcKind.date && f.kind != RcKind.tax).toList();
  static final List<RcField> _dateRc = kRcFields.where((RcField f) => f.kind == RcKind.date || f.kind == RcKind.tax).toList();

  late final TextEditingController _plate = TextEditingController(text: '${widget.existing?['vehicle_number'] ?? ''}');
  late final Map<String, TextEditingController> _text = <String, TextEditingController>{
    for (final (String, String) f in _ownerFields) f.$1: TextEditingController(text: _initialText(f.$1)),
    for (final RcField f in _textRc) f.key: TextEditingController(text: _initialText(f.key)),
  };
  late final Map<String, DateTime?> _dates = <String, DateTime?>{
    for (final RcField f in _dateRc) f.key: parseDate(widget.existing?[f.key]),
    for (final (String, String) d in kManualDates) d.$1: parseDate(widget.existing?[d.$1]),
  };
  late bool _lifetimeTax = widget.existing != null && isLifetimeTax(widget.existing!);
  late String? _staffId = widget.existing?['assigned_staff_id'] == null ? null : '${widget.existing?['assigned_staff_id']}';
  Json _vahan = <String, dynamic>{};
  final TextEditingController _dob = TextEditingController();
  bool _licenceBusy = false;
  String? _licenceError;
  String? _licenceInfo;
  bool _fromVahan = false;
  bool _busy = false;
  String? _error;

  bool get _editing => widget.existing != null;

  bool _isNumeric(String key) => _textRc.any((RcField f) => f.key == key && (f.kind == RcKind.number || f.kind == RcKind.money));

  String _initialText(String key) {
    final dynamic value = widget.existing?[key];
    if (value == null) return '';
    final String raw = '$value';
    // Numeric columns come back as '505.00'; show '505'. Masked addresses stay empty.
    if (_isNumeric(key)) return raw.replaceAll(RegExp(r'\.0+$'), '');
    if (RegExp(r'^\*+$').hasMatch(raw.trim())) return '';
    return raw;
  }

  @override
  void dispose() {
    _dob.dispose();
    _plate.dispose();
    for (final TextEditingController c in _text.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _fetch() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final Json found = await lookupVehicle(_plate.text);
      setState(() {
        for (final MapEntry<String, dynamic> e in found.entries) {
          if (e.value == null || '${e.value}'.trim().isEmpty) continue;
          if (_text.containsKey(e.key)) _text[e.key]!.text = _isNumeric(e.key) ? '${e.value}'.replaceAll(RegExp(r'\.0+$'), '') : '${e.value}';
          if (_dates.containsKey(e.key)) _dates[e.key] = parseDate(e.value);
        }
        _lifetimeTax = isLifetimeTax(found);
        if (found['vahan_data'] is Map) _vahan = asMap(found['vahan_data']);
        _fromVahan = true;
      });
      if (mounted) showMessage(context, 'RC details filled in from Vahan. Check the owner mobile and dates before saving.');
    } on ApiException catch (error) {
      setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Licence number and LMV / MCWG and TRANS validity from Vahan (PeriOne driving licence lookup).
  Future<void> _fetchLicence() async {
    setState(() {
      _licenceBusy = true;
      _licenceError = null;
    });
    try {
      final Json licence = await lookupLicence(_text['driving_license']!.text, _dob.text);
      setState(() {
        _text['driving_license']!.text = '${licence['driving_license']}';
        for (final String key in <String>['lmv_mcmg_valid_until', 'transport_valid_until']) {
          final DateTime? date = parseDate(licence[key]);
          if (date != null) _dates[key] = date;
        }
        _licenceInfo = licenceSummary(licence);
      });
      if (mounted) showMessage(context, 'Licence details filled in from Vahan.');
    } on ApiException catch (error) {
      setState(() => _licenceError = error.message);
    } finally {
      if (mounted) setState(() => _licenceBusy = false);
    }
  }

  Future<void> _pickDate(String key) async {
    final DateTime initial = _dates[key] ?? DateTime.now();
    final DateTime? picked = await showDatePicker(context: context, initialDate: initial, firstDate: DateTime(1980), lastDate: DateTime(2080));
    if (picked != null) setState(() => _dates[key] = picked);
  }

  Future<void> _save() async {
    final String plate = _plate.text.trim().toUpperCase().replaceAll(RegExp(r'\s+'), '');
    if (!RegExp(r'^[A-Z0-9-]{4,20}$').hasMatch(plate)) {
      setState(() => _error = 'Enter a valid registration number.');
      return;
    }
    if (_text['owner_name']!.text.trim().length < 2) {
      setState(() => _error = 'Enter the owner name.');
      return;
    }
    if (_text['owner_phone']!.text.replaceAll(RegExp(r'\D'), '').length < 10) {
      setState(() => _error = 'Enter the owner\'s 10-digit mobile number. Expiry alerts go to this number.');
      return;
    }
    for (final RcField f in _textRc.where((RcField f) => _isNumeric(f.key))) {
      final String value = _text[f.key]!.text.trim();
      if (value.isNotEmpty && num.tryParse(value) == null) {
        setState(() => _error = '${f.label}: use numbers only.');
        return;
      }
    }
    final Json body = <String, dynamic>{
      for (final MapEntry<String, TextEditingController> e in _text.entries)
        e.key: e.value.text.trim().isEmpty ? (_isNumeric(e.key) ? null : '') : e.value.text.trim(),
      for (final MapEntry<String, DateTime?> e in _dates.entries) e.key: e.value == null ? null : isoDate(e.value!),
      if (_lifetimeTax) 'tax_valid_until': null,
      'tax_valid_until_text': _lifetimeTax ? 'LTT' : '',
    };
    if (_vahan.isNotEmpty) body['vahan_data'] = _vahan;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_editing) {
        await ApiClient.instance.patch('/api/vehicles/${widget.existing!['id']}', body);
      } else {
        body['vehicle_number'] = plate;
        body['data_source'] = _fromVahan ? 'perione' : 'manual';
        if (widget.account.isAdmin && _staffId != null) body['assigned_staff_id'] = _staffId;
        await ApiClient.instance.post('/api/vehicles', body);
      }
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _grid(List<Widget> children) => LayoutBuilder(
    builder: (BuildContext context, BoxConstraints c) {
      final int columns = c.maxWidth >= 900 ? 3 : (c.maxWidth >= 560 ? 2 : 1);
      final double width = (c.maxWidth - (columns - 1) * 12) / columns;
      return Wrap(
        spacing: 12,
        runSpacing: 12,
        children: children.map((Widget w) => SizedBox(width: width, child: w)).toList(),
      );
    },
  );

  Widget _dateInput(String key, String label) {
    final DateTime? value = _dates[key];
    return InputDecorator(
      decoration: inputStyle(
        label,
        suffix: value == null
            ? null
            : IconButton(tooltip: 'Clear $label', icon: const Icon(Icons.clear, size: 18), onPressed: () => setState(() => _dates[key] = null)),
      ),
      child: InkWell(
        onTap: () => _pickDate(key),
        child: Text(value == null ? 'Not set - tap to choose' : formatDate(isoDate(value)), style: TextStyle(color: value == null ? kMuted : null)),
      ),
    );
  }

  Widget _rcInput(RcField f) {
    switch (f.kind) {
      case RcKind.date:
        return _dateInput(f.key, f.label);
      case RcKind.tax:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (_lifetimeTax) InputDecorator(decoration: inputStyle(f.label), child: const Text('Lifetime tax (LTT)')) else _dateInput(f.key, f.label),
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _lifetimeTax,
              onChanged: (bool? v) => setState(() => _lifetimeTax = v ?? false),
              title: const Text('Lifetime tax (LTT)'),
            ),
          ],
        );
      case RcKind.number:
      case RcKind.money:
        return TextField(controller: _text[f.key], keyboardType: TextInputType.number, decoration: inputStyle(f.label));
      case RcKind.address:
        return TextField(
          controller: _text[f.key],
          maxLines: 2,
          decoration: inputStyle(f.label, helper: 'Leave blank if Vahan hides it'),
        );
      case RcKind.text:
        return TextField(controller: _text[f.key], decoration: inputStyle(f.label));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_editing ? 'Edit ${text(widget.existing!['vehicle_number'])}' : 'Add a vehicle')),
      body: PageBody(
        children: <Widget>[
          if (_error != null) Notice(_error!),
          Panel(
            title: 'Vehicle number',
            subtitle: _editing
                ? null
                : (widget.account.isAdmin
                      ? 'Enter the number and fill the RC details from Vahan. Vehicles you add are approved straight away.'
                      : 'Enter the number and fill the RC details from Vahan. Vehicles you add are sent to the admin for approval.'),
            child: _grid(<Widget>[
              TextField(
                controller: _plate,
                enabled: !_editing,
                textCapitalization: TextCapitalization.characters,
                decoration: inputStyle('Registration number *'),
              ),
              if (!_editing)
                FilledButton.tonalIcon(
                  onPressed: _busy ? null : _fetch,
                  icon: const Icon(Icons.cloud_download_outlined),
                  label: const Text('Fill from Vahan (PeriOne)'),
                ),
              if (!_editing && widget.account.isAdmin)
                Select<String?>(
                  label: 'Assign to staff',
                  value: _staffId,
                  items: <(String?, String)>[(null, 'Unassigned'), ...widget.staff.map((Json s) => ('${s['id']}', text(s['full_name'])))],
                  onChanged: (String? v) => setState(() => _staffId = v),
                ),
            ]),
          ),
          Panel(
            title: 'Owner',
            subtitle: 'WhatsApp/SMS expiry alerts go to the mobile number, then the alternate if the first fails.',
            child: _grid(
              _ownerFields
                  .where(((String, String) f) => f.$1 != 'driving_license')
                  .map(
                    ((String, String) f) => TextField(
                      controller: _text[f.$1],
                      keyboardType: f.$1 == 'owner_name' ? TextInputType.name : TextInputType.phone,
                      textCapitalization: f.$1 == 'owner_name' ? TextCapitalization.words : TextCapitalization.none,
                      decoration: inputStyle(f.$2),
                    ),
                  )
                  .toList(),
            ),
          ),
          for (final (String, List<RcField>) g in kRcGroups)
            if (g.$2.any((RcField f) => f.key != 'vehicle_number'))
              Panel(
                title: g.$1,
                subtitle: g.$1 == 'Registration' ? 'From the Vahan RC.' : null,
                child: _grid(g.$2.where((RcField f) => f.key != 'vehicle_number').map(_rcInput).toList()),
              ),
          Panel(
            title: 'Driving licence (optional)',
            subtitle:
                "Enter the licence number and the holder's date of birth, then fill the licence validity from Vahan. "
                'The licence number and LMV / TRANS dates print on the JMR Licence Card and get expiry alerts.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _grid(<Widget>[
                  TextField(
                    controller: _text['driving_license'],
                    textCapitalization: TextCapitalization.characters,
                    decoration: inputStyle('Driving licence number'),
                  ),
                  TextField(
                    controller: _dob,
                    keyboardType: TextInputType.datetime,
                    decoration: inputStyle("Holder's date of birth", helper: 'Day-month-year, e.g. 26-02-1993. Only used for the lookup.'),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: _licenceBusy || _busy ? null : _fetchLicence,
                    icon: _licenceBusy
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.cloud_download_outlined),
                    label: Text(_licenceBusy ? 'Looking up…' : 'Fill from licence (Vahan)'),
                  ),
                  _dateInput('lmv_mcmg_valid_until', 'LMV / MCWG licence valid until'),
                  _dateInput('transport_valid_until', 'TRANS licence valid until'),
                ]),
                if (_licenceError != null) ...<Widget>[const SizedBox(height: 8), Notice(_licenceError!)],
                if (_licenceInfo != null) ...<Widget>[const SizedBox(height: 8), Notice(_licenceInfo!, success: true)],
                const SizedBox(height: 4),
                const Text(
                  "Vahan hides the licence holder's name, date of birth, address and photo, so the owner name is entered above.",
                  style: TextStyle(color: kMuted, fontSize: 12),
                ),
              ],
            ),
          ),
          Panel(
            title: 'Permits (optional)',
            subtitle: 'Not part of the Vahan RC. Add them when the vehicle has them; they get expiry alerts too.',
            child: _grid(<Widget>[
              _dateInput('permit_valid_until', 'Permit valid until'),
              _dateInput('national_permit_valid_until', 'National permit valid until'),
            ]),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: _busy ? null : _save,
              icon: const Icon(Icons.save_outlined),
              label: Text(_busy ? 'Saving...' : (_editing ? 'Save changes' : 'Add vehicle')),
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
