import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';

import '../core/api.dart';
import '../core/brand.dart';
import '../core/downloads.dart';
import '../core/widgets.dart';
import 'admin_pages.dart' show imageMime;
import 'automation_settings.dart';
import 'document_templates.dart';

/// Admin settings: business details and policies, document branding, messaging, alerts & security, and integrations.
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const DefaultTabController(
      length: 5,
      child: Column(
        children: <Widget>[
          Material(
            color: Colors.white,
            child: TabBar(
              isScrollable: true,
              tabs: <Tab>[
                Tab(text: 'Business'),
                Tab(text: 'Documents'),
                Tab(text: 'Messaging'),
                Tab(text: 'Alerts & security'),
                Tab(text: 'Integrations'),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              children: <Widget>[
                PageBody(maxWidth: 820, children: <Widget>[_AppLogoSettings(), _PaymentSettings(), _LegalSettings()]),
                PageBody(maxWidth: 980, children: <Widget>[DocumentTemplatesPanel(), _BrandingSettings()]),
                PageBody(maxWidth: 820, children: <Widget>[_BhashSmsSettings(), _ChannelSettings(), _TemplateSettings(), TestMessagesPanel()]),
                PageBody(maxWidth: 820, children: <Widget>[AlertAutomationPanel()]),
                PageBody(maxWidth: 820, children: <Widget>[_PerioneSettings(), PerioneApisPanel(), _GatewaySettings()]),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Wraps a settings form that loads its values once.
class _Section extends StatefulWidget {
  const _Section({required this.load, required this.builder});
  final Future<Json> Function() load;
  final Widget Function(BuildContext context, Json data) builder;

  @override
  State<_Section> createState() => _SectionState();
}

class _SectionState extends State<_Section> {
  late final Future<Json> _future = widget.load();

  @override
  Widget build(BuildContext context) {
    final Widget Function(BuildContext context, Json data) builder = widget.builder;
    return FutureBuilder<Json>(
      future: _future,
      builder: (BuildContext context, AsyncSnapshot<Json> snap) {
        if (snap.hasError) return Panel(child: Text('Could not load: ${snap.error}'));
        if (!snap.hasData) return const Panel(child: Center(child: CircularProgressIndicator()));
        return builder(context, snap.data!);
      },
    );
  }
}

Widget _gap() => const SizedBox(height: 12);

// ------------------------------------------------------------------ App logo

/// The logo in the app header, sign-in screens and portals (web, Android and iOS).
class _AppLogoSettings extends StatelessWidget {
  const _AppLogoSettings();

  @override
  Widget build(BuildContext context) => _Section(
    load: () => ApiClient.instance.getMap('/api/settings/app-logo'),
    builder: (_, Json d) => _AppLogoForm(data: d),
  );
}

class _AppLogoForm extends StatefulWidget {
  const _AppLogoForm({required this.data});
  final Json data;

  @override
  State<_AppLogoForm> createState() => _AppLogoFormState();
}

class _AppLogoFormState extends State<_AppLogoForm> {
  late String? _url = widget.data['logo_url'] as String?;
  late String? _source = widget.data['source'] as String?;
  bool _busy = false;

  Future<void> _send(Json body, String success) async {
    setState(() => _busy = true);
    await runAction(context, () async {
      final Json r = asMap(await ApiClient.instance.patch('/api/settings/app-logo', body));
      setState(() {
        _url = r['logo_url'] as String?;
        _source = r['source'] as String?;
      });
      BrandStore.instance.setPath(_url);
    }, success: success);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _upload() async {
    final XFile? file = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600);
    if (file == null) return;
    final Uint8List bytes = await file.readAsBytes();
    final String? mime = imageMime(bytes);
    if (!mounted) return;
    if (mime == null || bytes.length > 2 * 1024 * 1024) {
      showMessage(context, 'Upload the logo as a PNG, JPEG or WebP image under 2 MB.');
      return;
    }
    await _send(<String, dynamic>{'logo_data': base64Encode(bytes)}, 'Logo updated. It now shows across the website and apps.');
  }

  String get _status => switch (_source) {
    'app' => 'Your uploaded app logo is in use.',
    'document' => 'Using the logo from Documents → Shared branding. Upload one here to use a different logo in the app.',
    _ => 'Using the built-in JMR logo.',
  };

  @override
  Widget build(BuildContext context) {
    final String? url = _url;
    return Panel(
      title: 'App logo',
      subtitle:
          'Shown in the website header, sign-in screens, the admin and staff portals, and the Android and iOS apps. '
          'A wide PNG with a transparent background works best.',
      child: Row(
        children: <Widget>[
          Container(
            width: 200,
            height: 72,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              border: Border.all(color: const Color(0xFFEAECF0)),
              borderRadius: BorderRadius.circular(8),
            ),
            child: url == null
                ? Image.asset('assets/jmr-logo.png', fit: BoxFit.contain)
                : Image.network(
                    ApiClient.instance.uri(url).toString(),
                    key: ValueKey<String>(url),
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => Image.asset('assets/jmr-logo.png', fit: BoxFit.contain),
                  ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                FilledButton.tonalIcon(
                  onPressed: _busy ? null : _upload,
                  icon: const Icon(Icons.upload),
                  label: Text(_busy ? 'Uploading...' : 'Upload new logo'),
                ),
                if (_source == 'app')
                  TextButton(onPressed: _busy ? null : () => _send(<String, dynamic>{'remove': true}, 'App logo removed.'), child: const Text('Remove')),
                Text(_status, style: const TextStyle(color: kMuted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ Business

class _PaymentSettings extends StatelessWidget {
  const _PaymentSettings();

  @override
  Widget build(BuildContext context) => _Section(
    load: () => ApiClient.instance.getMap('/api/settings/payment-info/admin'),
    builder: (_, Json d) => _PaymentForm(data: d),
  );
}

class _PaymentForm extends StatefulWidget {
  const _PaymentForm({required this.data});
  final Json data;

  @override
  State<_PaymentForm> createState() => _PaymentFormState();
}

class _PaymentFormState extends State<_PaymentForm> {
  static const List<(String, String)> _keys = <(String, String)>[
    ('payee_name', 'Payee name'),
    ('upi_id', 'UPI ID'),
    ('bank_name', 'Bank name'),
    ('account_number', 'Account number'),
    ('ifsc', 'IFSC'),
  ];
  late final TextEditingController _fee = TextEditingController(text: '${widget.data['fee'] ?? 50}');
  late bool _feeOnAdd = widget.data['registration_fee_enabled'] != false;
  late final Map<String, TextEditingController> _c = <String, TextEditingController>{
    for (final (String, String) k in _keys) k.$1: TextEditingController(text: '${asMap(widget.data['instructions'])[k.$1] ?? ''}'),
  };
  bool _busy = false;

  @override
  void dispose() {
    _fee.dispose();
    for (final TextEditingController c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    await runAction(
      context,
      () => ApiClient.instance.patch('/api/settings/payment-info', <String, dynamic>{
        'fee': num.tryParse(_fee.text.trim()) ?? -1,
        'registration_fee_enabled': _feeOnAdd,
        'instructions': <String, String>{for (final MapEntry<String, TextEditingController> e in _c.entries) e.key: e.value.text.trim()},
      }),
      success: 'Payment settings saved.',
    );
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Panel(
      title: 'Service fee and payment details',
      subtitle: 'Shown to customers when they pay by UPI or bank transfer.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          TextField(
            controller: _fee,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: inputStyle('Fee (INR)', helper: 'Charged when a customer adds a vehicle, and as the JMR service fee for renewals.'),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Charge the fee when a customer adds a vehicle'),
            subtitle: const Text('Vehicles added by staff or admin are never charged.'),
            value: _feeOnAdd,
            onChanged: (bool v) => setState(() => _feeOnAdd = v),
          ),
          for (final (String, String) k in _keys) ...<Widget>[_gap(), TextField(controller: _c[k.$1], decoration: inputStyle(k.$2))],
          _gap(),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(onPressed: _busy ? null : _save, child: const Text('Save payment settings')),
          ),
        ],
      ),
    );
  }
}

class _LegalSettings extends StatelessWidget {
  const _LegalSettings();

  @override
  Widget build(BuildContext context) => _Section(
    load: () => ApiClient.instance.getMap('/api/settings/legal'),
    builder: (_, Json d) => _LegalForm(data: d),
  );
}

class _LegalForm extends StatefulWidget {
  const _LegalForm({required this.data});
  final Json data;

  @override
  State<_LegalForm> createState() => _LegalFormState();
}

class _LegalFormState extends State<_LegalForm> {
  static const List<(String, String)> _keys = <(String, String)>[
    ('terms_conditions', 'Terms and conditions'),
    ('privacy_policy', 'Privacy policy'),
    ('refund_policy', 'Refund and cancellation policy'),
  ];
  late final Map<String, TextEditingController> _c = <String, TextEditingController>{
    for (final (String, String) k in _keys) k.$1: TextEditingController(text: '${widget.data[k.$1] ?? ''}'),
  };
  bool _busy = false;

  @override
  void dispose() {
    for (final TextEditingController c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    await runAction(
      context,
      () => ApiClient.instance.patch('/api/settings/legal', <String, String>{
        for (final MapEntry<String, TextEditingController> e in _c.entries) e.key: e.value.text,
      }),
      success: 'Policies saved.',
    );
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final bool paused = _c['terms_conditions']!.text.trim().isEmpty || _c['privacy_policy']!.text.trim().isEmpty;
    return Panel(
      title: 'Policies',
      subtitle: 'Customers accept these when they create an account.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (paused) const Notice('Customer sign-up is paused until the terms and privacy policy are filled in.'),
          for (final (String, String) k in _keys) ...<Widget>[TextField(controller: _c[k.$1], maxLines: 8, minLines: 4, decoration: inputStyle(k.$2)), _gap()],
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(onPressed: _busy ? null : _save, child: const Text('Save policies')),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ Branding

class _BrandingSettings extends StatelessWidget {
  const _BrandingSettings();

  @override
  Widget build(BuildContext context) => _Section(
    load: () => ApiClient.instance.getMap('/api/settings/branding'),
    builder: (_, Json d) => _BrandingForm(data: d),
  );
}

class _BrandingForm extends StatefulWidget {
  const _BrandingForm({required this.data});
  final Json data;

  @override
  State<_BrandingForm> createState() => _BrandingFormState();
}

class _BrandingFormState extends State<_BrandingForm> {
  static const List<(String, String)> _keys = <(String, String)>[
    ('business_name', 'Business name'),
    ('tagline', 'Tagline'),
    ('contact_line', 'Contact line (phone, email)'),
    ('site_url', 'Website address for QR codes (https://...)'),
  ];
  late final Json _b = asMap(widget.data['branding']);
  late final Map<String, TextEditingController> _c = <String, TextEditingController>{
    for (final (String, String) k in _keys) k.$1: TextEditingController(text: '${_b[k.$1] ?? ''}'),
  };
  late bool _custom = widget.data['custom_logo'] == true;
  int _logoVersion = 0;
  bool _busy = false;

  @override
  void dispose() {
    for (final TextEditingController c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _send(Json extra, String success) async {
    setState(() => _busy = true);
    await runAction(context, () async {
      final Json r = asMap(
        await ApiClient.instance.patch('/api/settings/branding', <String, dynamic>{
          for (final MapEntry<String, TextEditingController> e in _c.entries) e.key: e.value.text.trim(),
          ...extra,
        }),
      );
      setState(() {
        _custom = r['custom_logo'] == true;
        _logoVersion++;
      });
      // The app falls back to this logo when no separate app logo is uploaded.
      BrandStore.instance.refresh();
    }, success: success);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _upload() async {
    final XFile? file = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600);
    if (file == null) return;
    final Uint8List bytes = await file.readAsBytes();
    final String? mime = imageMime(bytes);
    if (!mounted) return;
    if (mime == null || mime == 'image/webp' || bytes.length > 2 * 1024 * 1024) {
      showMessage(context, 'Upload the logo as a PNG or JPEG under 2 MB.');
      return;
    }
    await _send(<String, dynamic>{'logo_data': base64Encode(bytes)}, 'Logo uploaded.');
  }

  @override
  Widget build(BuildContext context) {
    return Panel(
      title: 'Shared branding',
      subtitle: 'Shared by both templates: business name, tagline, contact line, website (for QR codes) and the default logo. Each template can use its own logo and colour.',
      actions: <Widget>[
        OutlinedButton.icon(
          onPressed: () => openExternal(context, ApiClient.instance.uri('/api/settings/branding/preview.pdf')),
          icon: const Icon(Icons.picture_as_pdf_outlined),
          label: const Text('Preview PDF'),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 180,
                height: 70,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  border: Border.all(color: const Color(0xFFEAECF0)),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: FutureBuilder<Uint8List>(
                  key: ValueKey<int>(_logoVersion),
                  future: ApiClient.instance.getBytes('/api/settings/branding/logo'),
                  builder: (BuildContext context, AsyncSnapshot<Uint8List> snap) => snap.hasData
                      ? Image.memory(snap.data!, fit: BoxFit.contain)
                      : const Center(
                          child: Text('No logo', style: TextStyle(color: kMuted)),
                        ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    FilledButton.tonalIcon(onPressed: _busy ? null : _upload, icon: const Icon(Icons.upload), label: const Text('Upload logo')),
                    if (_custom)
                      TextButton(
                        onPressed: _busy ? null : () => _send(<String, dynamic>{'remove_logo': true}, 'Uploaded logo removed.'),
                        child: const Text('Remove uploaded logo'),
                      ),
                    Text(_custom ? 'Your uploaded logo is in use.' : 'Using the built-in JMR logo.', style: const TextStyle(color: kMuted)),
                  ],
                ),
              ),
            ],
          ),
          _gap(),
          for (final (String, String) k in _keys) ...<Widget>[TextField(controller: _c[k.$1], decoration: inputStyle(k.$2)), _gap()],
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(onPressed: _busy ? null : () => _send(<String, dynamic>{}, 'Branding saved.'), child: const Text('Save branding')),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ Messaging channels

const Map<String, List<(String, String)>> _providerFields = <String, List<(String, String)>>{
  'email/smtp': <(String, String)>[
    ('host', 'SMTP host'),
    ('port', 'Port (587 or 465)'),
    ('username', 'Username'),
    ('from_email', 'From address'),
    ('subject_prefix', 'Email subject'),
  ],
  'sms/bhashsms': <(String, String)>[
    ('endpoint', 'API endpoint'),
    ('username', 'Username'),
    ('sender_id', 'Approved sender ID'),
    ('priority', 'Priority (ndnd)'),
    ('stype', 'Type (normal)'),
  ],
  'whatsapp/bhashsms': <(String, String)>[
    ('endpoint', 'API endpoint'),
    ('username', 'Username'),
    ('sender_id', 'Sender ID'),
    ('stype', 'Type (normal)'),
    ('template_expired', 'Template ID: expired'),
    ('template_critical', 'Template ID: expires today/tomorrow'),
    ('template_urgent', 'Template ID: 7 days'),
    ('template_warning', 'Template ID: 30 days'),
  ],
  'whatsapp/http_api': <(String, String)>[('endpoint', 'API endpoint (https://...)')],
};
const Map<String, List<(String, String)>> _providers = <String, List<(String, String)>>{
  'email': <(String, String)>[('smtp', 'SMTP')],
  'sms': <(String, String)>[('bhashsms', 'BhashSMS')],
  'whatsapp': <(String, String)>[('bhashsms', 'BhashSMS WhatsApp'), ('http_api', 'Other HTTP API')],
};

class _ChannelSettings extends StatelessWidget {
  const _ChannelSettings();

  @override
  Widget build(BuildContext context) => _Section(
    load: () async => <String, dynamic>{'items': await ApiClient.instance.items('/api/settings/notifications')},
    builder: (_, Json d) => Column(children: asMaps(d['items']).map((Json c) => _ChannelForm(data: c)).toList()),
  );
}

class _ChannelForm extends StatefulWidget {
  const _ChannelForm({required this.data});
  final Json data;

  @override
  State<_ChannelForm> createState() => _ChannelFormState();
}

class _ChannelFormState extends State<_ChannelForm> {
  late final String _channel = '${widget.data['channel']}';
  late String _provider = '${widget.data['provider']}'.isEmpty ? _providers[_channel]!.first.$1 : '${widget.data['provider']}';
  late bool _enabled = widget.data['enabled'] == true;
  late bool _secretSaved = widget.data['secret_configured'] == true;
  late final Json _config = asMap(widget.data['public_config']);
  final Map<String, TextEditingController> _c = <String, TextEditingController>{};
  final TextEditingController _secret = TextEditingController();
  late bool _secure = _config['secure'] == true;
  bool _busy = false;

  TextEditingController _ctrl(String key) => _c.putIfAbsent(key, () => TextEditingController(text: '${_config[key] ?? ''}'));

  @override
  void dispose() {
    for (final TextEditingController c in _c.values) {
      c.dispose();
    }
    _secret.dispose();
    super.dispose();
  }

  Future<void> _save({bool clear = false}) async {
    setState(() => _busy = true);
    final List<(String, String)> fields = _providerFields['$_channel/$_provider'] ?? <(String, String)>[];
    final Json config = <String, dynamic>{for (final (String, String) f in fields) f.$1: _ctrl(f.$1).text.trim()};
    if (_channel == 'email') {
      config['port'] = int.tryParse('${config['port']}') ?? 587;
      config['secure'] = _secure;
    }
    final bool ok = await runAction(
      context,
      () => ApiClient.instance.patch('/api/settings/notifications/$_channel', <String, dynamic>{
        'enabled': _enabled,
        'provider': _provider,
        'public_config': config,
        if (_secret.text.isNotEmpty) 'secret': _secret.text,
        if (clear) 'clear_secret': true,
      }),
      success: '${_channel.toUpperCase()} settings saved.',
    );
    if (ok) {
      setState(() {
        _secretSaved = clear ? false : (_secretSaved || _secret.text.isNotEmpty);
        _secret.clear();
      });
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final List<(String, String)> fields = _providerFields['$_channel/$_provider'] ?? <(String, String)>[];
    final String title = <String, String>{'sms': 'SMS', 'whatsapp': 'WhatsApp', 'email': 'Email'}[_channel] ?? _channel;
    return Panel(
      title: title,
      actions: <Widget>[
        Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Text('Enabled'),
            Switch(value: _enabled, onChanged: (bool v) => setState(() => _enabled = v)),
          ],
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if ((_providers[_channel] ?? <(String, String)>[]).length > 1) ...<Widget>[
            Select<String>(
              label: 'Provider',
              value: _provider,
              items: _providers[_channel]!,
              onChanged: (String? v) => setState(() => _provider = v ?? _provider),
            ),
            _gap(),
          ],
          for (final (String, String) f in fields) ...<Widget>[TextField(controller: _ctrl(f.$1), decoration: inputStyle(f.$2)), _gap()],
          if (_channel == 'email')
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Use SSL (port 465)'),
              value: _secure,
              onChanged: (bool v) => setState(() => _secure = v),
            ),
          TextField(
            controller: _secret,
            obscureText: true,
            decoration: inputStyle(
              _provider == 'http_api' ? 'Bearer token' : 'Password',
              helper: _secretSaved ? 'Saved securely. Leave blank to keep it.' : 'Not saved yet.',
            ),
          ),
          _gap(),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            children: <Widget>[
              if (_secretSaved) TextButton(onPressed: _busy ? null : () => _save(clear: true), child: const Text('Remove saved password')),
              FilledButton(onPressed: _busy ? null : _save, child: Text('Save $title settings')),
            ],
          ),
        ],
      ),
    );
  }
}

class _TemplateSettings extends StatelessWidget {
  const _TemplateSettings();

  @override
  Widget build(BuildContext context) => _Section(
    load: () async => <String, dynamic>{'items': await ApiClient.instance.items('/api/settings/message-templates')},
    builder: (_, Json d) => Panel(
      title: 'Expiry message templates',
      subtitle: 'Placeholders: {{owner_name}}, {{vehicle_number}}, {{document}}, {{expires_on}}',
      child: Column(children: asMaps(d['items']).map((Json t) => _TemplateForm(data: t)).toList()),
    ),
  );
}

class _TemplateForm extends StatefulWidget {
  const _TemplateForm({required this.data});
  final Json data;

  @override
  State<_TemplateForm> createState() => _TemplateFormState();
}

class _TemplateFormState extends State<_TemplateForm> {
  late final TextEditingController _title = TextEditingController(text: '${widget.data['title'] ?? ''}');
  late final TextEditingController _body = TextEditingController(text: '${widget.data['body'] ?? ''}');
  late bool _enabled = widget.data['enabled'] != false;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  '${widget.data['channel']}'.toUpperCase(),
                  style: const TextStyle(fontWeight: FontWeight.w700, color: kMuted),
                ),
              ),
              const Text('On'),
              Switch(value: _enabled, onChanged: (bool v) => setState(() => _enabled = v)),
            ],
          ),
          TextField(controller: _title, decoration: inputStyle('Title / email subject')),
          _gap(),
          TextField(controller: _body, maxLines: 4, decoration: inputStyle('Message')),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () => runAction(
                context,
                () => ApiClient.instance.patch('/api/settings/message-templates/${widget.data['id']}', <String, dynamic>{
                  'title': _title.text.trim(),
                  'body': _body.text.trim(),
                  'enabled': _enabled,
                }),
                success: 'Template saved.',
              ),
              child: const Text('Save template'),
            ),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ Integrations

Future<Json> _integration(String key) async {
  final List<Json> items = await ApiClient.instance.items('/api/settings/integrations');
  return items.firstWhere((Json i) => i['service_key'] == key, orElse: () => <String, dynamic>{});
}

class _PerioneSettings extends StatelessWidget {
  const _PerioneSettings();

  @override
  Widget build(BuildContext context) => _Section(
    load: () => _integration('vehicle_by_number'),
    builder: (_, Json d) => _PerioneForm(data: d),
  );
}

class _PerioneForm extends StatefulWidget {
  const _PerioneForm({required this.data});
  final Json data;

  @override
  State<_PerioneForm> createState() => _PerioneFormState();
}

class _PerioneFormState extends State<_PerioneForm> {
  late final Json _d = widget.data;
  late final TextEditingController _base = TextEditingController(text: '${_d['base_url'] ?? ''}');
  late final TextEditingController _path = TextEditingController(text: '${_d['endpoint_path'] ?? ''}'.replaceFirst(RegExp(r'^/+'), ''));
  late final TextEditingController _param = TextEditingController(text: '${_d['param_name'] ?? 'vehicle_number'}');
  late final TextEditingController _challanPath = TextEditingController(
    text: '${_d['challan_endpoint_path'] ?? 'vahan/echallan'}'.replaceFirst(RegExp(r'^/+'), ''),
  );
  final TextEditingController _clientId = TextEditingController();
  final TextEditingController _clientSecret = TextEditingController();
  final TextEditingController _clientEmail = TextEditingController();
  late bool _enabled = _d['enabled'] == true;
  late bool _challan = _d['challan_enabled'] == true;
  late String _env = '${_d['vahan_environment'] ?? 'production'}';
  bool _busy = false;

  @override
  void dispose() {
    for (final TextEditingController c in <TextEditingController>[_base, _path, _param, _challanPath, _clientId, _clientSecret, _clientEmail]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    // The API replaces every field, so send the saved request and mapping settings back unchanged.
    final Json body = <String, dynamic>{
      'enabled': _enabled,
      'base_url': _base.text.trim(),
      'endpoint_path': _path.text.trim().replaceFirst(RegExp(r'^/+'), ''),
      'http_method': _d['http_method'] ?? 'POST',
      'param_name': _param.text.trim(),
      'param_location': _d['param_location'] ?? 'body',
      'request_params': _d['request_params'] ?? <String, dynamic>{},
      'response_root': _d['response_root'] ?? '',
      'field_map': _d['field_map'] ?? <String, dynamic>{},
      'challan_enabled': _challan,
      'challan_endpoint_path': _challanPath.text.trim().replaceFirst(RegExp(r'^/+'), ''),
      'challan_http_method': _d['challan_http_method'] ?? 'POST',
      'challan_param_name': _d['challan_param_name'] ?? 'vehicle_number',
      'challan_param_location': _d['challan_param_location'] ?? 'body',
      'challan_request_params': _d['challan_request_params'] ?? <String, dynamic>{},
      'challan_response_root': _d['challan_response_root'] ?? '',
      'challan_field_map': _d['challan_field_map'] ?? <String, dynamic>{},
      'vahan_environment': _env,
      if (_clientId.text.trim().isNotEmpty) 'perione_client_id': _clientId.text.trim(),
      if (_clientSecret.text.trim().isNotEmpty) 'perione_client_secret': _clientSecret.text.trim(),
      if (_clientEmail.text.trim().isNotEmpty) 'perione_client_email': _clientEmail.text.trim(),
    };
    final bool ok = await runAction(
      context,
      () => ApiClient.instance.patch('/api/settings/integrations/vehicle_by_number', body),
      success: 'PeriOne settings saved.',
    );
    if (ok) {
      _clientSecret.clear();
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    String saved(String key) => _d[key] == true ? 'Saved. Leave blank to keep it.' : 'Not saved yet.';
    return Panel(
      title: 'PeriOne Vahan',
      subtitle: 'Fills vehicle details from the registration number and looks up e-Challan fines.',
      actions: <Widget>[
        Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Text('Vehicle lookup'),
            Switch(value: _enabled, onChanged: (bool v) => setState(() => _enabled = v)),
          ],
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Text('Fines lookup'),
            Switch(value: _challan, onChanged: (bool v) => setState(() => _challan = v)),
          ],
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Select<String>(
            label: 'Environment',
            value: _env,
            items: const <(String, String)>[('production', 'Production'), ('staging', 'Staging')],
            onChanged: (String? v) => setState(() => _env = v ?? _env),
          ),
          _gap(),
          TextField(controller: _base, decoration: inputStyle('Base URL (https://api.perione.in)')),
          _gap(),
          TextField(controller: _path, decoration: inputStyle('Vehicle lookup path (vahan/vehicleno)')),
          _gap(),
          TextField(controller: _param, decoration: inputStyle('Vehicle number field name')),
          _gap(),
          TextField(controller: _challanPath, decoration: inputStyle('e-Challan path (vahan/echallan)')),
          _gap(),
          TextField(
            controller: _clientId,
            decoration: inputStyle('Client ID', helper: saved('perione_client_id_configured')),
          ),
          _gap(),
          TextField(
            controller: _clientSecret,
            obscureText: true,
            decoration: inputStyle('Client secret', helper: saved('perione_client_secret_configured')),
          ),
          _gap(),
          TextField(
            controller: _clientEmail,
            decoration: inputStyle('Account email (if PeriOne asks for it)', helper: saved('perione_client_email_configured')),
          ),
          _gap(),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(onPressed: _busy ? null : _save, child: const Text('Save PeriOne settings')),
          ),
        ],
      ),
    );
  }
}

class _GatewaySettings extends StatelessWidget {
  const _GatewaySettings();

  @override
  Widget build(BuildContext context) => _Section(
    load: () => _integration('payment_gateway'),
    builder: (_, Json d) => _GatewayForm(data: d),
  );
}

class _GatewayForm extends StatefulWidget {
  const _GatewayForm({required this.data});
  final Json data;

  @override
  State<_GatewayForm> createState() => _GatewayFormState();
}

class _GatewayFormState extends State<_GatewayForm> {
  late final Json _d = widget.data;
  late String _provider = '${_d['gateway_provider'] ?? 'razorpay'}';
  late String _env = '${_d['gateway_environment'] ?? 'sandbox'}';
  late bool _enabled = _d['enabled'] == true;
  late final TextEditingController _key = TextEditingController(text: '${_d['gateway_public_key'] ?? ''}');
  late final TextEditingController _version = TextEditingController(text: '${_d['gateway_api_version'] ?? '2026-01-01'}');
  final TextEditingController _secret = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _key.dispose();
    _version.dispose();
    _secret.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    await runAction(
      context,
      () => ApiClient.instance.patch('/api/settings/integrations/payment_gateway', <String, dynamic>{
        'enabled': _enabled,
        'gateway_provider': _provider,
        'gateway_environment': _env,
        'gateway_public_key': _key.text.trim(),
        'gateway_api_version': _version.text.trim(),
        if (_secret.text.trim().isNotEmpty) 'gateway_secret': _secret.text.trim(),
      }),
      success: 'Payment gateway saved.',
    );
    _secret.clear();
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final bool secretSaved = _provider == 'razorpay' ? _d['razorpay_secret_configured'] == true : _d['cashfree_secret_configured'] == true;
    return Panel(
      title: 'Online payment gateway',
      subtitle: 'Card and UPI checkout. Customers can always pay by UPI/bank transfer and upload proof.',
      actions: <Widget>[
        Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Text('Enabled'),
            Switch(value: _enabled, onChanged: (bool v) => setState(() => _enabled = v)),
          ],
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Select<String>(
            label: 'Provider',
            value: _provider,
            items: const <(String, String)>[('razorpay', 'Razorpay'), ('cashfree', 'Cashfree')],
            onChanged: (String? v) => setState(() => _provider = v ?? _provider),
          ),
          _gap(),
          Select<String>(
            label: 'Environment',
            value: _env,
            items: const <(String, String)>[('sandbox', 'Test / sandbox'), ('live', 'Live')],
            onChanged: (String? v) => setState(() => _env = v ?? _env),
          ),
          _gap(),
          TextField(controller: _key, decoration: inputStyle(_provider == 'razorpay' ? 'Key ID (rzp_...)' : 'App ID')),
          _gap(),
          TextField(
            controller: _secret,
            obscureText: true,
            decoration: inputStyle(
              _provider == 'razorpay' ? 'Key secret' : 'Secret key',
              helper: secretSaved ? 'Saved. Leave blank to keep it.' : 'Not saved yet.',
            ),
          ),
          if (_provider == 'cashfree') ...<Widget>[_gap(), TextField(controller: _version, decoration: inputStyle('API version'))],
          _gap(),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(onPressed: _busy ? null : _save, child: const Text('Save gateway')),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ BhashSMS

class _BhashSmsSettings extends StatelessWidget {
  const _BhashSmsSettings();

  @override
  Widget build(BuildContext context) => _Section(
    load: () => ApiClient.instance.getMap('/api/settings/bhashsms'),
    builder: (_, Json d) => _BhashSmsForm(data: d),
  );
}

class _BhashSmsForm extends StatefulWidget {
  const _BhashSmsForm({required this.data});
  final Json data;

  @override
  State<_BhashSmsForm> createState() => _BhashSmsFormState();
}

class _BhashSmsFormState extends State<_BhashSmsForm> {
  late final TextEditingController _endpoint = TextEditingController(text: '${widget.data['endpoint'] ?? 'https://bhashsms.com/api/sendmsg.php'}');
  late final TextEditingController _username = TextEditingController(text: '${widget.data['username'] ?? ''}');
  late final TextEditingController _password = TextEditingController();
  late final TextEditingController _senderId = TextEditingController(text: '${widget.data['sender_id'] ?? 'JMRTRP'}');
  late final TextEditingController _entityId = TextEditingController(text: '${widget.data['entity_id'] ?? ''}');
  late final TextEditingController _templateOtp = TextEditingController(text: '${widget.data['template_otp'] ?? 'veh_notif2109'}');
  late final TextEditingController _templateExpired = TextEditingController(text: '${widget.data['template_expired'] ?? 'veh_docs2109'}');
  late final TextEditingController _templateCritical = TextEditingController(text: '${widget.data['template_critical'] ?? 'veh_docexp219'}');
  late final TextEditingController _templateUrgent = TextEditingController(text: '${widget.data['template_urgent'] ?? 'veh_doc7re219'}');
  late final TextEditingController _templateWarning = TextEditingController(text: '${widget.data['template_warning'] ?? 'veh_doc15re219'}');

  final TextEditingController _testPhone = TextEditingController();
  late bool _enabledSms = widget.data['enabled_sms'] == true;
  late bool _enabledWhatsapp = widget.data['enabled_whatsapp'] == true;
  late bool _hasPassword = widget.data['secret_configured'] == true;
  bool _busy = false;
  bool _testing = false;
  String? _testResult;

  @override
  void dispose() {
    _endpoint.dispose();
    _username.dispose();
    _password.dispose();
    _senderId.dispose();
    _entityId.dispose();
    _templateOtp.dispose();
    _templateExpired.dispose();
    _templateCritical.dispose();
    _templateUrgent.dispose();
    _templateWarning.dispose();
    _testPhone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    final Json payload = <String, dynamic>{
      'endpoint': _endpoint.text.trim(),
      'username': _username.text.trim(),
      'sender_id': _senderId.text.trim(),
      'entity_id': _entityId.text.trim(),
      if (_password.text.isNotEmpty) 'password': _password.text,
      'template_otp': _templateOtp.text.trim(),
      'template_expired': _templateExpired.text.trim(),
      'template_critical': _templateCritical.text.trim(),
      'template_urgent': _templateUrgent.text.trim(),
      'template_warning': _templateWarning.text.trim(),
      'enabled_sms': _enabledSms,
      'enabled_whatsapp': _enabledWhatsapp,
    };
    final bool ok = await runAction(context, () => ApiClient.instance.patch('/api/settings/bhashsms', payload), success: 'BhashSMS configuration saved.');
    if (ok) {
      setState(() {
        if (_password.text.isNotEmpty) _hasPassword = true;
        _password.clear();
      });
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _sendTest(String channel) async {
    final String p = _testPhone.text.trim();
    if (p.isEmpty) {
      showMessage(context, 'Enter a destination phone number to test.');
      return;
    }
    setState(() {
      _testing = true;
      _testResult = null;
    });
    try {
      final Json res = await ApiClient.instance.post('/api/settings/bhashsms/test', <String, dynamic>{'phone': p, 'channel': channel});
      setState(() => _testResult = '${channel.toUpperCase()} sent! Reference: ${res['providerReference']}');
      if (mounted) showMessage(context, 'BhashSMS test $channel sent successfully!');
    } on ApiException catch (e) {
      setState(() => _testResult = 'Failed: ${e.message}');
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Panel(
      title: 'BhashSMS Gateway Configuration',
      subtitle: 'High-deliverability SMS and WhatsApp expiry alerts gateway.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Enable SMS via BhashSMS'),
                  value: _enabledSms,
                  onChanged: (bool v) => setState(() => _enabledSms = v),
                ),
              ),
              Expanded(
                child: SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Enable WhatsApp via BhashSMS'),
                  value: _enabledWhatsapp,
                  onChanged: (bool v) => setState(() => _enabledWhatsapp = v),
                ),
              ),
            ],
          ),
          _gap(),
          TextField(controller: _endpoint, decoration: inputStyle('API Endpoint URL')),
          _gap(),
          Row(
            children: <Widget>[
              Expanded(
                child: TextField(controller: _username, decoration: inputStyle('BhashSMS Username')),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _password,
                  obscureText: true,
                  decoration: inputStyle('Password / API Key', helper: _hasPassword ? 'Saved in vault. Leave blank to keep.' : 'Not configured yet.'),
                ),
              ),
            ],
          ),
          _gap(),
          Row(
            children: <Widget>[
              Expanded(
                child: TextField(controller: _senderId, decoration: inputStyle('Sender ID (e.g. JMRTRP)')),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(controller: _entityId, decoration: inputStyle('DLT Entity ID (India)')),
              ),
            ],
          ),
          _gap(),
          const Text(
            'Approved Template IDs (WhatsApp / DLT)',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: kMuted),
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              Expanded(
                child: TextField(controller: _templateOtp, decoration: inputStyle('OTP Template (veh_notif2109)')),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(controller: _templateExpired, decoration: inputStyle('Expired Template (veh_docs2109)')),
              ),
            ],
          ),
          _gap(),
          Row(
            children: <Widget>[
              Expanded(
                child: TextField(controller: _templateCritical, decoration: inputStyle('Critical 0-1d (veh_docexp219)')),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(controller: _templateUrgent, decoration: inputStyle('Urgent 2-7d (veh_doc7re219)')),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(controller: _templateWarning, decoration: inputStyle('Warning 8-15d (veh_doc15re219)')),
              ),
            ],
          ),
          _gap(),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(onPressed: _busy ? null : _save, icon: const Icon(Icons.save_outlined), label: const Text('Save BhashSMS Settings')),
          ),
          const Divider(height: 32),
          const Text('Test Delivery', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              Expanded(
                child: TextField(controller: _testPhone, keyboardType: TextInputType.phone, decoration: inputStyle('Mobile number (+91... / 10 digits)')),
              ),
              const SizedBox(width: 12),
              OutlinedButton.icon(onPressed: _testing ? null : () => _sendTest('sms'), icon: const Icon(Icons.sms_outlined), label: const Text('Test SMS')),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: _testing ? null : () => _sendTest('whatsapp'),
                icon: const Icon(Icons.chat_outlined),
                label: const Text('Test WhatsApp'),
              ),
            ],
          ),
          if (_testResult != null) ...<Widget>[const SizedBox(height: 8), Notice(_testResult!, success: !_testResult!.startsWith('Failed'))],
        ],
      ),
    );
  }
}
