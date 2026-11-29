import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/downloads.dart';
import '../core/format.dart';
import 'site_style.dart';

/// Public RC & DL PDF download page: any visitor can enter vehicle / licence details, pay the fee, and download the card.
class SiteDocumentDownloads extends StatefulWidget {
  const SiteDocumentDownloads({super.key});

  @override
  State<SiteDocumentDownloads> createState() => _SiteDocumentDownloadsState();
}

class _SiteDocumentDownloadsState extends State<SiteDocumentDownloads> {
  bool _isDl = false;
  final TextEditingController _vehicleNo = TextEditingController();
  final TextEditingController _dlNo = TextEditingController();
  final TextEditingController _dob = TextEditingController();
  final TextEditingController _phone = TextEditingController();
  final TextEditingController _email = TextEditingController();
  final TextEditingController _utr = TextEditingController();

  num _rcFee = 25;
  num _dlFee = 25;
  Json _paymentInfo = <String, dynamic>{};
  bool _busy = false;
  bool _submittingUtr = false;
  String? _error;
  String? _notice;
  Json? _order;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    ApiClient.instance.getMap('/api/public/doc-orders/fees').then((Json f) {
      if (!mounted) return;
      setState(() {
        _rcFee = num.tryParse('${f['rc_download_fee']}') ?? 25;
        _dlFee = num.tryParse('${f['dl_download_fee']}') ?? 25;
      });
    }).catchError((Object _) {});
    ApiClient.instance.getMap('/api/settings/payment-info').then((Json info) {
      if (!mounted) return;
      setState(() => _paymentInfo = info);
    }).catchError((Object _) {});
  }

  @override
  void dispose() {
    _poll?.cancel();
    _vehicleNo.dispose();
    _dlNo.dispose();
    _dob.dispose();
    _phone.dispose();
    _email.dispose();
    _utr.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final Json res = _isDl
          ? asMap(
              await ApiClient.instance.post('/api/public/doc-orders/dl', <String, dynamic>{
                'driving_license': _dlNo.text.trim(),
                'date_of_birth': _dob.text.trim(),
                if (_phone.text.trim().isNotEmpty) 'phone': _phone.text.trim(),
                if (_email.text.trim().isNotEmpty) 'email': _email.text.trim(),
              }),
            )
          : asMap(
              await ApiClient.instance.post('/api/public/doc-orders/rc', <String, dynamic>{
                'vehicle_number': _vehicleNo.text.trim(),
                if (_phone.text.trim().isNotEmpty) 'phone': _phone.text.trim(),
                if (_email.text.trim().isNotEmpty) 'email': _email.text.trim(),
              }),
            );
      if (!mounted) return;
      setState(() {
        _order = res;
        _notice = null;
      });
      if (res['paid'] != true && '${res['checkout_url'] ?? ''}'.isNotEmpty) {
        _startPolling('${res['order_ref']}');
      }
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submitUtr(String ref) async {
    if (_utr.text.trim().length < 5) {
      setState(() => _error = 'Enter a valid UTR / transaction reference.');
      return;
    }
    setState(() {
      _submittingUtr = true;
      _error = null;
      _notice = null;
    });
    try {
      final Json res = asMap(
        await ApiClient.instance.post('/api/public/doc-orders/$ref/manual', <String, dynamic>{
          'utr': _utr.text.trim(),
        }),
      );
      if (!mounted) return;
      _utr.clear();
      setState(() => _notice = '${res['message'] ?? 'UTR submitted. Click Check Payment Status once verified.'}');
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _submittingUtr = false);
    }
  }

  void _startPolling(String ref) {
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 5), (_) => _checkStatus(ref));
  }

  Future<void> _checkStatus(String ref) async {
    try {
      final Json s = await ApiClient.instance.getMap('/api/public/doc-orders/$ref/status');
      if (!mounted) return;
      setState(() => _order = <String, dynamic>{...?_order, ...s});
      if (s['paid'] == true) _poll?.cancel();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final num activeFee = _isDl ? _dlFee : _rcFee;
    final Json? order = _order;
    final bool paid = order?['paid'] == true;

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: SiteFrame(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const Eyebrow('Instant Download'),
                const SizedBox(height: 12),
                Text(
                  'Download RC or Driving Licence',
                  style: TextStyle(fontSize: Site.wide(context) ? 36 : 28, fontWeight: FontWeight.w800, color: Site.ink, height: 1.1),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Enter your vehicle registration number or driving licence details, complete the ₹25 payment, and download your digital card immediately.',
                  style: TextStyle(color: Site.body, fontSize: 15, height: 1.5),
                ),
                const SizedBox(height: 24),
                Wrap(
                  spacing: 10,
                  children: <Widget>[
                    ChoiceChip(
                      label: Text('RC Download (₹${_rcFee.toStringAsFixed(0)})'),
                      selected: !_isDl,
                      onSelected: (_) => setState(() {
                        _isDl = false;
                        _order = null;
                        _error = null;
                        _poll?.cancel();
                      }),
                    ),
                    ChoiceChip(
                      label: Text('DL Download (₹${_dlFee.toStringAsFixed(0)})'),
                      selected: _isDl,
                      onSelected: (_) => setState(() {
                        _isDl = true;
                        _order = null;
                        _error = null;
                        _poll?.cancel();
                      }),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Site.line),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      if (_error != null) ...<Widget>[
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(color: const Color(0xFFFEF3F2), borderRadius: BorderRadius.circular(8)),
                          child: Text(_error!, style: const TextStyle(color: Color(0xFFB42318), fontWeight: FontWeight.w600)),
                        ),
                        const SizedBox(height: 14),
                      ],
                      if (!_isDl)
                        TextField(
                          controller: _vehicleNo,
                          textCapitalization: TextCapitalization.characters,
                          decoration: const InputDecoration(
                            labelText: 'Vehicle Registration Number',
                            hintText: 'e.g. AP39RF9599',
                            border: OutlineInputBorder(),
                          ),
                        )
                      else ...<Widget>[
                        TextField(
                          controller: _dlNo,
                          textCapitalization: TextCapitalization.characters,
                          decoration: const InputDecoration(
                            labelText: 'Driving Licence Number',
                            hintText: 'e.g. AP03920170001234',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _dob,
                          decoration: const InputDecoration(
                            labelText: 'Date of Birth (DD-MM-YYYY)',
                            hintText: 'e.g. 26-02-1993',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: TextField(
                              controller: _phone,
                              keyboardType: TextInputType.phone,
                              decoration: const InputDecoration(
                                labelText: 'Mobile (optional)',
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              controller: _email,
                              keyboardType: TextInputType.emailAddress,
                              decoration: const InputDecoration(
                                labelText: 'Email (optional)',
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: Site.redDeep,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 16),
                        ),
                        onPressed: _busy ? null : _submit,
                        icon: const Icon(Icons.download_outlined),
                        label: Text(
                          _busy
                              ? 'Fetching details...'
                              : (activeFee > 0 ? 'Fetch & Pay ₹${activeFee.toStringAsFixed(0)}' : 'Fetch & Download'),
                        ),
                      ),
                      if (order != null) ...<Widget>[
                        const Divider(height: 28),
                        Text(
                          'Order ${text(order['order_ref'])} · ${text(order['identifier'])}',
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                        ),
                        if ('${order['owner_name'] ?? order['holder_name'] ?? ''}'.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              'Name: ${text(order['owner_name'] ?? order['holder_name'])}',
                              style: const TextStyle(color: Site.body),
                            ),
                          ),
                        const SizedBox(height: 12),
                        if (paid)
                          FilledButton.icon(
                            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF047857), foregroundColor: Colors.white),
                            onPressed: () => openExternal(context, ApiClient.instance.uri('${order['download_url']}')),
                            icon: const Icon(Icons.picture_as_pdf_outlined),
                            label: Text('Download ${_isDl ? 'DL' : 'RC'} PDF'),
                          )
                        else ...<Widget>[
                          if (_notice != null) ...<Widget>[
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(color: const Color(0xFFECFDF3), borderRadius: BorderRadius.circular(8)),
                              child: Text(_notice!, style: const TextStyle(color: Color(0xFF027A48), fontWeight: FontWeight.w600)),
                            ),
                            const SizedBox(height: 12),
                          ],
                          Wrap(
                            spacing: 10,
                            runSpacing: 8,
                            children: <Widget>[
                              if ('${order['checkout_url'] ?? ''}'.isNotEmpty)
                                FilledButton.icon(
                                  onPressed: () => openExternal(context, Uri.parse('${order['checkout_url']}')),
                                  icon: const Icon(Icons.bolt_outlined),
                                  label: Text('Pay Online (₹${activeFee.toStringAsFixed(0)})'),
                                ),
                              OutlinedButton.icon(
                                onPressed: () => _checkStatus('${order['order_ref']}'),
                                icon: const Icon(Icons.refresh),
                                label: const Text('Check Payment Status'),
                              ),
                            ],
                          ),
                          if (_paymentInfo['manual_enabled'] != false &&
                              ('${asMap(_paymentInfo['instructions'])['upi_id'] ?? ''}'.isNotEmpty ||
                                  '${asMap(_paymentInfo['instructions'])['account_number'] ?? ''}'.isNotEmpty)) ...<Widget>[
                            const SizedBox(height: 16),
                            Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: Site.paper,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: Site.line),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  const Text('Or Pay Manually (UPI / Bank Transfer)', style: TextStyle(fontWeight: FontWeight.w700)),
                                  const SizedBox(height: 4),
                                  if ('${asMap(_paymentInfo['instructions'])['upi_id'] ?? ''}'.isNotEmpty)
                                    Text('UPI ID: ${asMap(_paymentInfo['instructions'])['upi_id']}', style: const TextStyle(fontSize: 13)),
                                  if ('${asMap(_paymentInfo['instructions'])['account_number'] ?? ''}'.isNotEmpty)
                                    Text(
                                      'Bank: ${asMap(_paymentInfo['instructions'])['bank_name']} · A/C: ${asMap(_paymentInfo['instructions'])['account_number']} · IFSC: ${asMap(_paymentInfo['instructions'])['ifsc']}',
                                      style: const TextStyle(fontSize: 13),
                                    ),
                                  const SizedBox(height: 10),
                                  Row(
                                    children: <Widget>[
                                      Expanded(
                                        child: TextField(
                                          controller: _utr,
                                          decoration: const InputDecoration(
                                            labelText: 'UTR / Transaction Reference',
                                            border: OutlineInputBorder(),
                                            isDense: true,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      FilledButton.tonal(
                                        onPressed: _submittingUtr ? null : () => _submitUtr('${order['order_ref']}'),
                                        child: Text(_submittingUtr ? 'Sending...' : 'Submit UTR'),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
