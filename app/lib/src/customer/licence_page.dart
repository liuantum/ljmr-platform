import 'package:material_ui/material_ui.dart' hide Text;
import 'package:url_launcher/url_launcher.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/image_upload.dart';
import '../core/widgets.dart';
import '../management/licence_lookup.dart';
import 'checkout.dart';
import 'ui.dart';

/// "My driving licence": the customer's own licence, separate from their vehicles.
/// Number + date of birth (verified on Vahan when JMR has the lookup on), a passport-size photo and a signature.
/// The Driving Licence Card (Govt Format) is made from these.
class MyLicenceScreen extends StatefulWidget {
  const MyLicenceScreen({super.key});

  @override
  State<MyLicenceScreen> createState() => _MyLicenceScreenState();
}

class _MyLicenceScreenState extends State<MyLicenceScreen> {
  final TextEditingController _number = TextEditingController();
  final TextEditingController _holder = TextEditingController();
  DateTime? _dob;
  DateTime? _lmv;
  DateTime? _trans;
  Json? _licence;
  num _dlFee = 25;
  bool _lookupEnabled = false;
  bool _loading = true;
  bool _busy = false;
  // The number + date of birth now on screen were fetched from Vahan; changing either clears it.
  Json? _vahan;
  String? _error;
  String? _info;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _number.dispose();
    _holder.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final Json data = await ApiClient.instance.getMap('/api/customer/licence');
      final Json? l = data['licence'] == null ? null : asMap(data['licence']);
      setState(() {
        _licence = l;
        _dlFee = (data['dl_fee'] as num?) ?? 25;
        _lookupEnabled = data['lookup_enabled'] == true;
        _number.text = '${l?['driving_license'] ?? ''}';
        _holder.text = '${(l?['holder_name'] ?? '').toString().isNotEmpty ? l!['holder_name'] : data['account_name'] ?? ''}';
        _dob = parseDate(l?['date_of_birth'] ?? data['account_dob']);
        _lmv = parseDate(l?['lmv_mcmg_valid_until']);
        _trans = parseDate(l?['transport_valid_until']);
        _loading = false;
      });
    } on ApiException catch (error) {
      setState(() {
        _error = error.message;
        _loading = false;
      });
    }
  }

  String get _dmy => _dob == null ? '' : '${_dob!.day.toString().padLeft(2, '0')}-${_dob!.month.toString().padLeft(2, '0')}-${_dob!.year}';

  Future<void> _verify() async {
    if (_dob == null) {
      setState(() => _error = 'Choose your date of birth first.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    try {
      final Json found = await lookupLicence(_number.text, _dmy);
      setState(() {
        _vahan = found;
        _number.text = '${found['driving_license']}';
        _lmv = parseDate(found['lmv_mcmg_valid_until']);
        _trans = parseDate(found['transport_valid_until']);
        _info = licenceSummary(found);
      });
    } on ApiException catch (error) {
      setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (_number.text.trim().length < 8) {
      setState(() => _error = 'Enter your driving licence number.');
      return;
    }
    if (_dob == null) {
      setState(() => _error = 'Choose your date of birth.');
      return;
    }
    if (_lookupEnabled && _vahan == null) {
      setState(() => _error = 'Tap "Verify on Vahan" first.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final Json r = asMap(
        await ApiClient.instance.post('/api/customer/licence', <String, dynamic>{
          'driving_license': _number.text.trim(),
          'date_of_birth': isoDate(_dob!),
          'holder_name': _holder.text.trim(),
          if (!_lookupEnabled) 'lmv_mcmg_valid_until': _lmv == null ? null : isoDate(_lmv!),
          if (!_lookupEnabled) 'transport_valid_until': _trans == null ? null : isoDate(_trans!),
        }),
      );
      setState(() {
        _licence = asMap(r['licence']);
        _vahan = null;
        _info = 'Licence saved.';
      });
    } on ApiException catch (error) {
      setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _upload(String which) async {
    final String? image = await pickImageBase64(
      context,
      which == 'photo' ? ImageSize.passport : ImageSize.signature,
      title: which == 'photo' ? 'Passport-size photo' : 'Your signature',
    );
    if (image == null || !mounted) return;
    final bool ok = await runAction(
      context,
      () => ApiClient.instance.post('/api/customer/licence/$which', <String, dynamic>{'image': image}),
      success: which == 'photo' ? 'Photo saved.' : 'Signature saved.',
    );
    if (ok) await _load();
  }

  Future<void> _openCard() async {
    final bool paid = _licence?['dl_paid'] == true || _dlFee <= 0;
    if (!paid) {
      final bool? payNow = await showDialog<bool>(
        context: context,
        builder: (BuildContext dialogContext) => AlertDialog(
          title: const Text('DL Download Charges'),
          content: Text('A fee of ₹${_dlFee.toStringAsFixed(0)} from your JMR Wallet applies to download your Driving Licence PDF.'),
          actions: <Widget>[
            TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: Text('Pay ₹${_dlFee.toStringAsFixed(0)}')),
          ],
        ),
      );
      if (payNow != true || !mounted) return;
      final bool? ok = await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(
          builder: (_) => CheckoutScreen(
            vehicle: <String, dynamic>{'vehicle_number': _number.text.trim()},
            purpose: 'my_licence_download',
          ),
        ),
      );
      await _load();
      if (ok != true || !mounted) return;
    }
    try {
      final Json link = asMap(await ApiClient.instance.post('/api/download-links', <String, dynamic>{'kind': 'my_licence'}));
      final bool opened = await launchUrl(ApiClient.instance.uri('${link['path']}'), mode: LaunchMode.externalApplication, webOnlyWindowName: '_blank');
      if (!opened && mounted) showMessage(context, 'Could not open the download.');
    } on ApiException catch (error) {
      if (mounted) showMessage(context, error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final Json? l = _licence;
    final bool saved = '${l?['driving_license'] ?? ''}'.isNotEmpty;
    final bool verified = l?['verified_at'] != null;
    return Scaffold(
      appBar: redAppBar('My driving licence'),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
        onRefresh: _load,
        child: PageBody(
              maxWidth: 680,
              children: <Widget>[
                if (_error != null) Notice(_error!),
                if (_info != null) Notice(_info!, success: true),
                const SectionTitle('Licence details'),
                SoftCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      if (saved)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Row(
                            children: <Widget>[
                              Icon(verified ? Icons.verified_outlined : Icons.info_outline, color: verified ? const Color(0xFF067647) : kMuted),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  verified ? 'Verified on Vahan ${formatDate(l!['verified_at'])}' : 'Saved (not verified on Vahan)',
                                  style: TextStyle(color: verified ? const Color(0xFF067647) : kMuted, fontWeight: FontWeight.w600),
                                ),
                              ),
                            ],
                          ),
                        ),
                      TextField(
                        controller: _number,
                        textCapitalization: TextCapitalization.characters,
                        onChanged: (_) => setState(() => _vahan = null),
                        decoration: const InputDecoration(labelText: 'Driving licence number *', hintText: 'e.g. AP0920110012345', isDense: true),
                      ),
                      const SizedBox(height: 12),
                      DobField(
                        label: 'Date of birth (as on the licence) *',
                        value: _dob,
                        onChanged: (DateTime? d) => setState(() {
                          _dob = d;
                          _vahan = null;
                        }),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _holder,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(labelText: 'Name on the licence', helperText: 'Vahan hides the name, so check it here.', isDense: true),
                      ),
                      const SizedBox(height: 12),
                      if (_lookupEnabled) ...<Widget>[
                        if (_vahan == null)
                          FilledButton.tonalIcon(
                            onPressed: _busy ? null : _verify,
                            icon: const Icon(Icons.cloud_download_outlined),
                            label: Text(_busy ? 'Checking…' : (verified ? 'Re-verify on Vahan' : 'Verify on Vahan')),
                          ),
                        if (_vahan != null || saved)
                          Wrap(
                            children: <Widget>[
                              Field('LMV / MCWG valid until', _lmv == null ? '-' : formatDate(isoDate(_lmv!)), width: 180),
                              Field('TRANS valid until', _trans == null ? 'Not on this licence' : formatDate(isoDate(_trans!)), width: 180),
                              if ('${l?['licence_classes'] ?? ''}'.isNotEmpty) Field('Vehicle classes', '${l!['licence_classes']}', width: 180),
                            ],
                          ),
                      ] else ...<Widget>[
                        DateField(label: 'LMV / MCWG valid until', value: _lmv, onChanged: (DateTime? d) => setState(() => _lmv = d)),
                        const SizedBox(height: 12),
                        DateField(label: 'TRANS valid until (if any)', value: _trans, onChanged: (DateTime? d) => setState(() => _trans = d)),
                      ],
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: _busy || (_lookupEnabled && _vahan == null && !saved) ? null : _save,
                        child: Text(_busy ? 'Saving…' : (saved ? 'Save changes' : 'Save licence')),
                      ),
                    ],
                  ),
                ),
                const SectionTitle('Photo and signature'),
                SoftCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      const Text(
                        'Printed on your Driving Licence Card. Use a recent passport-size photo on a plain background, and sign on white paper.',
                        style: TextStyle(color: kMuted, fontSize: 13),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 16,
                        runSpacing: 16,
                        children: <Widget>[
                          _imageBox(
                            'Passport-size photo',
                            l?['photo_url'] == null ? null : '${l!['photo_url']}',
                            width: 105,
                            height: 135,
                            onTap: () => _upload('photo'),
                          ),
                          _imageBox(
                            'Signature',
                            l?['signature_url'] == null ? null : '${l!['signature_url']}',
                            width: 200,
                            height: 80,
                            onTap: () => _upload('signature'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SectionTitle('Driving Licence Card (Govt Format)'),
                SoftCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Text(
                        saved
                            ? 'A government-format card with your licence details, validity, photo and signature. It is a JMR record, not a government licence: for the official one use DigiLocker or mParivahan.'
                            : 'Save your licence above to get your Driving Licence Card.',
                        style: const TextStyle(color: kMuted, fontSize: 13),
                      ),
                      const SizedBox(height: 12),
                      if (saved)
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: <Widget>[
                            Pill(validityOf(l!['lmv_mcmg_valid_until'])),
                            FilledButton.icon(
                              onPressed: _openCard,
                              icon: Icon((_licence?['dl_paid'] == true || _dlFee <= 0) ? Icons.download_outlined : Icons.lock_open_outlined),
                              label: Text((_licence?['dl_paid'] == true || _dlFee <= 0) ? 'Download DL (Govt Format)' : 'Pay ₹${_dlFee.toStringAsFixed(0)} & Download DL'),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ],
            ),
      ),
    );
  }

  Widget _imageBox(String label, String? url, {required double width, required double height, required VoidCallback onTap}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            width: width,
            height: height,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: const Color(0xFFF9FAFB),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFD0D5DD)),
            ),
            child: url == null
                ? const Center(child: Icon(Icons.add_a_photo_outlined, color: kMuted))
                : ApiImage(url, width: width, height: height, fit: BoxFit.contain),
          ),
        ),
        const SizedBox(height: 4),
        Text(label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
        TextButton(
          style: TextButton.styleFrom(padding: EdgeInsets.zero, visualDensity: VisualDensity.compact),
          onPressed: onTap,
          child: Text(url == null ? 'Upload' : 'Change'),
        ),
      ],
    );
  }
}
