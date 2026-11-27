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
import 'perione_settings.dart';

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
                PageBody(maxWidth: 980, children: <Widget>[DocumentTemplatesPanel()]),
                _MessagingTabs(),
                PageBody(maxWidth: 820, children: <Widget>[AlertAutomationPanel()]),
                PageBody(maxWidth: 820, children: <Widget>[PerioneSettingsPanel(), _GatewaySettings()]),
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
  static const List<(String, String)> _renewalDocKeys = <(String, String)>[
    ('Insurance', 'Insurance Renewal (INR)'),
    ('Fitness certificate', 'Fitness Certificate (FC) Renewal (INR)'),
    ('Road tax', 'Road Tax Payment (INR)'),
    ('PUC certificate', 'PUC Certificate Renewal (INR)'),
    ('Permit', 'State Permit Renewal (INR)'),
    ('National permit', 'National Permit Renewal (INR)'),
    ('Transport certificate', 'Transport Certificate Renewal (INR)'),
    ('LMV / MC / MG', 'Driving Licence (DL) Renewal (INR)'),
  ];
  late final TextEditingController _fee = TextEditingController(text: '${widget.data['fee'] ?? 50}');
  late bool _feeOnAdd = widget.data['registration_fee_enabled'] != false;
  late bool _manualEnabled = widget.data['manual_payments_enabled'] != false;
  late final Map<String, TextEditingController> _c = <String, TextEditingController>{
    for (final (String, String) k in _keys) k.$1: TextEditingController(text: '${asMap(widget.data['instructions'])[k.$1] ?? ''}'),
  };
  late final Map<String, TextEditingController> _renewalFeeControllers = <String, TextEditingController>{
    for (final (String, String) k in _renewalDocKeys)
      k.$1: TextEditingController(text: '${asMap(widget.data['renewal_fees'])[k.$1] ?? (k.$1 == 'PUC certificate' ? 100 : (k.$1 == 'Fitness certificate' ? 1000 : (k.$1 == 'National permit' ? 2500 : (k.$1 == 'Permit' ? 1500 : 500))))}'),
  };
  bool _busy = false;

  @override
  void dispose() {
    _fee.dispose();
    for (final TextEditingController c in _c.values) {
      c.dispose();
    }
    for (final TextEditingController c in _renewalFeeControllers.values) {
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
        'manual_payments_enabled': _manualEnabled,
        'instructions': <String, String>{for (final MapEntry<String, TextEditingController> e in _c.entries) e.key: e.value.text.trim()},
        'renewal_fees': <String, num>{
          for (final MapEntry<String, TextEditingController> e in _renewalFeeControllers.entries)
            e.key: num.tryParse(e.value.text.trim()) ?? 0,
        },
      }),
      success: 'Payment and renewal pricing settings saved.',
    );
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Panel(
      title: 'Service fee, renewal amounts and payment details',
      subtitle: 'Configured fees charged when customers add vehicles or renew documents.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          TextField(
            controller: _fee,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: inputStyle('Vehicle Registration Fee (INR)', helper: 'Charged when a customer adds a vehicle to their account.'),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Charge the fee when a customer adds a vehicle'),
            subtitle: const Text('Vehicles added by staff or admin are never charged.'),
            value: _feeOnAdd,
            onChanged: (bool v) => setState(() => _feeOnAdd = v),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Allow manual UPI / bank transfer payments'),
            subtitle: const Text('Customers can pay manually and enter their transaction UTR reference.'),
            value: _manualEnabled,
            onChanged: (bool v) => setState(() => _manualEnabled = v),
          ),
          const SizedBox(height: 16),
          const Text('Document Renewal Service Amounts', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          const Text('Set the fee for each specific document renewal request.', style: TextStyle(color: kMuted, fontSize: 13)),
          const SizedBox(height: 8),
          for (final (String, String) doc in _renewalDocKeys) ...<Widget>[
            _gap(),
            TextField(
              controller: _renewalFeeControllers[doc.$1],
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: inputStyle(doc.$2),
            ),
          ],
          const SizedBox(height: 16),
          const Text('Bank & UPI Account Instructions', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          const Text('Details displayed to customers when paying manually via UPI or bank transfer.', style: TextStyle(color: kMuted, fontSize: 13)),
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

/// Settings > Messaging: one tab per channel. Each tab holds only that channel's settings, messages and test.
class _MessagingTabs extends StatelessWidget {
  const _MessagingTabs();

  @override
  Widget build(BuildContext context) {
    return const DefaultTabController(
      length: 3,
      child: Column(
        children: <Widget>[
          Material(
            color: Colors.white,
            child: TabBar(
              tabs: <Tab>[
                Tab(icon: Icon(Icons.chat_outlined), text: 'WhatsApp'),
                Tab(icon: Icon(Icons.sms_outlined), text: 'SMS'),
                Tab(icon: Icon(Icons.mail_outline), text: 'Email'),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              children: <Widget>[
                PageBody(maxWidth: 820, children: <Widget>[_BhashSmsSettings()]),
                PageBody(maxWidth: 820, children: <Widget>[_ChannelSettings(channel: 'sms'), _TemplateSettings(channel: 'sms'), _ChannelTest(channel: 'sms')]),
                PageBody(maxWidth: 820, children: <Widget>[_ChannelSettings(channel: 'email'), _TemplateSettings(channel: 'email'), _ChannelTest(channel: 'email')]),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

const Map<String, List<(String, String)>> _providerFields = <String, List<(String, String)>>{
  'email/smtp': <(String, String)>[
    ('host', 'SMTP host'),
    ('port', 'Port (587 or 465)'),
    ('username', 'Username'),
    ('from_email', 'From address'),
    ('subject_prefix', 'Email subject'),
  ],
  'sms/bhashsms': <(String, String)>[
    ('username', 'Username'),
    ('sender_id', 'Approved sender ID'),
    ('priority', 'Priority (ndnd)'),
    ('stype', 'Type (normal)'),
  ],
};
const Map<String, List<(String, String)>> _providers = <String, List<(String, String)>>{
  'email': <(String, String)>[('smtp', 'SMTP')],
  'sms': <(String, String)>[('bhashsms', 'BhashSMS')],
};

/// Provider settings for one channel ('sms' or 'email'). WhatsApp has its own form (_BhashSmsSettings).
class _ChannelSettings extends StatelessWidget {
  const _ChannelSettings({required this.channel});
  final String channel;

  @override
  Widget build(BuildContext context) => _Section(
    load: () async => <String, dynamic>{'items': await ApiClient.instance.items('/api/settings/notifications')},
    builder: (_, Json d) => Column(children: asMaps(d['items']).where((Json c) => c['channel'] == channel).map((Json c) => _ChannelForm(data: c)).toList()),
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
    final String title = <String, String>{'sms': 'SMS (BhashSMS)', 'email': 'Email (SMTP)'}[_channel] ?? _channel;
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
              FilledButton(onPressed: _busy ? null : _save, child: Text('Save ${_channel == 'sms' ? 'SMS' : 'email'} settings')),
            ],
          ),
        ],
      ),
    );
  }
}

/// The expiry reminder text for one channel. SMS and email each have their own; WhatsApp uses approved templates instead.
class _TemplateSettings extends StatelessWidget {
  const _TemplateSettings({required this.channel});
  final String channel;

  @override
  Widget build(BuildContext context) => _Section(
    load: () async => <String, dynamic>{'items': await ApiClient.instance.items('/api/settings/message-templates')},
    builder: (_, Json d) => Panel(
      title: channel == 'sms' ? 'SMS expiry message' : 'Email expiry message',
      subtitle: channel == 'sms'
          ? 'Sent by SMS on the reminder days. The text must match your DLT-registered SMS template, or operators will block it.'
          : 'Sent by email on the reminder days.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          ...asMaps(d['items']).where((Json t) => t['channel'] == channel).map((Json t) => _TemplateForm(data: t)),
          const Text(
            'Placeholders: {{owner_name}}, {{vehicle_number}}, {{document}}, {{expires_on}}',
            style: TextStyle(color: kMuted, fontSize: 12),
          ),
        ],
      ),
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
  late final bool _email = widget.data['channel'] == 'email';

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
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Send this message'),
            value: _enabled,
            onChanged: (bool v) => setState(() => _enabled = v),
          ),
          TextField(controller: _title, decoration: inputStyle(_email ? 'Email subject' : 'Name (for your reference)')),
          _gap(),
          TextField(controller: _body, maxLines: _email ? 8 : 4, decoration: inputStyle('Message')),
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

/// Sends one real SMS or email with the saved settings.
class _ChannelTest extends StatefulWidget {
  const _ChannelTest({required this.channel});
  final String channel;

  @override
  State<_ChannelTest> createState() => _ChannelTestState();
}

class _ChannelTestState extends State<_ChannelTest> {
  final TextEditingController _to = TextEditingController();
  bool _busy = false;
  String? _result;
  bool _ok = false;

  bool get _email => widget.channel == 'email';

  @override
  void dispose() {
    _to.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final String to = _to.text.trim();
    if (!_email && to.replaceAll(RegExp(r'\D'), '').length < 10) {
      showMessage(context, 'Enter the 10-digit mobile number to send the test SMS to.');
      return;
    }
    setState(() {
      _busy = true;
      _result = null;
    });
    try {
      final Json r = asMap(await ApiClient.instance.post('/api/settings/notifications/${widget.channel}/test', <String, dynamic>{if (to.isNotEmpty) 'destination': to}));
      _ok = true;
      _result = '${r['message'] ?? 'Sent.'}';
    } on ApiException catch (e) {
      _ok = false;
      _result = e.message;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Panel(
      title: _email ? 'Send a test email' : 'Send a test SMS',
      subtitle: 'Save first. The test uses the saved settings.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          TextField(
            controller: _to,
            keyboardType: _email ? TextInputType.emailAddress : TextInputType.phone,
            decoration: inputStyle(_email ? 'Email address (blank = your own)' : 'Mobile number (10 digits)'),
          ),
          _gap(),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: _busy ? null : _send,
              icon: Icon(_email ? Icons.mail_outline : Icons.sms_outlined),
              label: Text(_email ? 'Send test email' : 'Send test SMS'),
            ),
          ),
          if (_result != null) ...<Widget>[const SizedBox(height: 12), Notice(_result!, success: _ok)],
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

// ------------------------------------------------------------------ WhatsApp (BhashSMS)

/// The one place WhatsApp is set up: BhashSMS account, sender IDs and approved template names.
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
  /// Template field key, label, when it is used, and the text of the approved template.
  static const List<(String, String, String)> _templates = <(String, String, String)>[
    ('template_warning', '8–15 days left', '"…expiring within 15 days: {{2}}. Please plan their renewal soon."'),
    ('template_urgent', '4–7 days left', '"URGENT REMINDER … expiring within the next 7 days: {{2}}."'),
    ('template_critical', '0–3 days left', '"…are expiring very soon: {{2}}. Urgent renewal is required."'),
    ('template_expired', 'Expired (day after expiry)', '"…for your vehicle {{1}} have EXPIRED: {{2}}."'),
    ('template_test', 'Test message', '"Hello, this is a test notification for vehicle {{1}}. Status: {{2}}."'),
  ];

  late final Map<String, TextEditingController> _c = <String, TextEditingController>{
    for (final String k in <String>['username', 'sender_id', 'otp_sender_id', 'template_otp', ..._templates.map(((String, String, String) t) => t.$1)])
      k: TextEditingController(text: '${widget.data[k] ?? ''}'),
  };
  final TextEditingController _password = TextEditingController();
  final TextEditingController _testPhone = TextEditingController();
  late bool _enabled = widget.data['enabled'] == true;
  late bool _passwordSaved = widget.data['password_saved'] == true;
  bool _busy = false;
  String? _testResult;
  bool _testOk = false;

  @override
  void dispose() {
    for (final TextEditingController c in <TextEditingController>[..._c.values, _password, _testPhone]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    final bool ok = await runAction(
      context,
      () => ApiClient.instance.patch('/api/settings/bhashsms', <String, dynamic>{
        'enabled': _enabled,
        for (final MapEntry<String, TextEditingController> e in _c.entries) e.key: e.value.text.trim(),
        if (_password.text.isNotEmpty) 'password': _password.text,
      }),
      success: 'WhatsApp settings saved.',
    );
    if (ok) {
      setState(() {
        if (_password.text.isNotEmpty) _passwordSaved = true;
        _password.clear();
      });
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _sendTest(String kind) async {
    final String phone = _testPhone.text.trim();
    if (phone.isEmpty) {
      showMessage(context, 'Enter the mobile number to send the test to.');
      return;
    }
    setState(() {
      _busy = true;
      _testResult = null;
    });
    try {
      final Json r = asMap(await ApiClient.instance.post('/api/settings/bhashsms/test', <String, dynamic>{'phone': phone, 'kind': kind}));
      _testOk = true;
      _testResult = 'Sent with template ${r['template']}. BhashSMS replied: ${r['reply']}';
    } on ApiException catch (e) {
      _testOk = false;
      _testResult = e.message;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _row(List<Widget> children) => LayoutBuilder(
    builder: (BuildContext context, BoxConstraints box) => box.maxWidth < 560
        ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: <Widget>[for (final Widget w in children) ...<Widget>[w, _gap()]])
        : Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                for (int i = 0; i < children.length; i++) ...<Widget>[if (i > 0) const SizedBox(width: 12), Expanded(child: children[i])],
              ],
            ),
          ),
  );

  @override
  Widget build(BuildContext context) {
    return Panel(
      title: 'WhatsApp (BhashSMS)',
      subtitle: 'Expiry reminders and sign-in codes on WhatsApp. Only approved templates can be sent.',
      actions: <Widget>[
        Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Text('On'),
            Switch(value: _enabled, onChanged: (bool v) => setState(() => _enabled = v)),
          ],
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const Text('Account', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          _row(<Widget>[
            TextField(controller: _c['username'], decoration: inputStyle('BhashSMS user name', helper: 'Exactly as given, spaces included.')),
            TextField(
              controller: _password,
              obscureText: true,
              decoration: inputStyle('Password', helper: _passwordSaved ? 'Saved securely. Leave blank to keep it.' : 'Not saved yet.'),
            ),
          ]),
          _row(<Widget>[
            TextField(controller: _c['sender_id'], decoration: inputStyle('Sender ID', helper: 'For reminders, e.g. BUZWAP')),
            TextField(controller: _c['otp_sender_id'], decoration: inputStyle('OTP sender ID', helper: 'Leave blank to use the sender ID above.')),
          ]),
          const SizedBox(height: 4),
          const Text('Approved template names', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          const Text(
            'Each reminder fills {{1}} with the vehicle number and {{2}} with the documents and date, '
            'for example "Insurance & PUC certificate (expires 16-12-2026)".',
            style: TextStyle(color: kMuted, fontSize: 12),
          ),
          const SizedBox(height: 12),
          for (final (String, String, String) t in _templates) ...<Widget>[
            TextField(controller: _c[t.$1], decoration: inputStyle(t.$2, helper: t.$3)),
            _gap(),
          ],
          TextField(
            controller: _c['template_otp'],
            decoration: inputStyle('Sign-in code (OTP)', helper: 'An approved AUTHENTICATION template; {{1}} is the code. Leave blank to send codes by SMS.'),
          ),
          _gap(),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(onPressed: _busy ? null : _save, icon: const Icon(Icons.save_outlined), label: const Text('Save WhatsApp settings')),
          ),
          const Divider(height: 32),
          const Text('Send a test', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          const Text('Save first. The test uses the saved settings.', style: TextStyle(color: kMuted, fontSize: 12)),
          const SizedBox(height: 8),
          TextField(controller: _testPhone, keyboardType: TextInputType.phone, decoration: inputStyle('Mobile number (10 digits)')),
          _gap(),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              OutlinedButton.icon(onPressed: _busy ? null : () => _sendTest('otp'), icon: const Icon(Icons.lock_outline), label: const Text('Send sample OTP')),
              FilledButton.icon(onPressed: _busy ? null : () => _sendTest('test'), icon: const Icon(Icons.chat_outlined), label: const Text('Send test message')),
            ],
          ),
          if (_testResult != null) ...<Widget>[const SizedBox(height: 12), Notice(_testResult!, success: _testOk)],
        ],
      ),
    );
  }
}
