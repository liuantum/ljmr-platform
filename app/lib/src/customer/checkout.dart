import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart' hide Text;
import 'package:image_picker/image_picker.dart';

import '../core/api.dart';
import '../core/downloads.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/widgets.dart';
import 'ui.dart';
import 'upi_apps.dart';
import 'wallet_page.dart';

/// Order summary and payment method for the JMR service fee, a renewal request, or a new vehicle's registration fee ([purpose] 'registration').
/// Online payments open the provider's hosted page; the status is always read back from the provider.
class CheckoutScreen extends StatefulWidget {
  const CheckoutScreen({super.key, required this.vehicle, this.renewalRequestId, this.document, this.documents, this.purpose, this.generatedRcId});
  final Json vehicle;
  final String? renewalRequestId;
  final String? purpose;
  final String? document;
  final List<String>? documents;
  final String? generatedRcId;

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> with WidgetsBindingObserver {
  Json _info = <String, dynamic>{};
  num _walletBalance = 0;
  bool _busy = true;
  String? _error;
  Json? _payment;
  String _status = '';
  Timer? _poll;
  int _checks = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    _poll?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Coming back from the payment page: check straight away.
    if (state == AppLifecycleState.resumed && _payment != null && _status == 'pending') _check();
  }

  Future<void> _load() async {
    try {
      final Json info = await ApiClient.instance.getMap(
        '/api/settings/payment-info',
        query: <String, String>{
          if (widget.documents != null && widget.documents!.isNotEmpty) 'documents': widget.documents!.join(','),
          if (widget.document != null) 'document': widget.document!,
          if (widget.purpose != null) 'purpose': widget.purpose!,
        },
      );
      num walletBal = 0;
      try {
        final Json w = await ApiClient.instance.getMap('/api/customer/wallet');
        walletBal = num.tryParse('${w['balance']}') ?? 0;
      } catch (_) {}
      setState(() {
        _info = info;
        _walletBalance = walletBal;
      });
    } on ApiException catch (error) {
      setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Map<String, dynamic> get _target => <String, dynamic>{
    if (widget.vehicle['id'] != null) 'vehicle_id': '${widget.vehicle['id']}',
    'generated_rc_id': ?widget.generatedRcId,
    'renewal_request_id': ?widget.renewalRequestId,
    'purpose': ?widget.purpose,
    if (widget.documents != null && widget.documents!.isNotEmpty) 'documents': widget.documents,
  };

  Future<void> _payFromWallet() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ApiClient.instance.post('/api/customer/wallet/pay', _target);
      if (!mounted) return;
      setState(() => _status = 'success');
      showMessage(context, 'Paid from JMR Wallet!');
      Navigator.of(context).pop(true);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _check() async {
    final Json? payment = _payment;
    if (payment == null) return;
    _checks++;
    try {
      final Json r = asMap(await ApiClient.instance.post('/api/customer/payments/${payment['transaction_id']}/refresh'));
      if (!mounted) return;
      setState(() => _status = '${r['status']}');
      if (_status != 'pending' || _checks > 100) _poll?.cancel();
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final Json v = widget.vehicle;
    final Json? payment = _payment;
    final bool registration = widget.purpose == 'registration';
    final String item = registration
        ? 'Vehicle registration fee'
        : widget.purpose == 'rc_download'
            ? 'RC PDF download'
            : (widget.purpose == 'dl_download' || widget.purpose == 'my_licence_download')
                ? 'DL PDF download'
                : (widget.documents != null && widget.documents!.isNotEmpty
                    ? '${widget.documents!.join(', ')} renewal'
                    : (widget.document == null ? 'JMR service fee' : '${widget.document} renewal'));
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? _) {
        if (!didPop) Navigator.of(context).pop(_status == 'success');
      },
      child: Scaffold(
        appBar: redAppBar('Payment checkout'),
        body: PageBody(
          maxWidth: 620,
          children: <Widget>[
            if (_error != null) Notice(_error!),
            const SectionTitle('Order summary'),
            SoftCard(
              child: Column(
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      const VehicleAvatar(size: 44),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(text(v['vehicle_number']), style: const TextStyle(fontWeight: FontWeight.w800)),
                            Text(item, style: const TextStyle(color: kMuted)),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 24),
                  Row(
                    children: <Widget>[
                      Expanded(child: Text(registration ? 'Registration fee' : 'JMR service fee')),
                      Text(_busy && _info.isEmpty ? '...' : formatMoney(_info['fee'])),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: <Widget>[
                      const Expanded(
                        child: Text('Total amount', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                      ),
                      Text(_busy && _info.isEmpty ? '...' : formatMoney(_info['fee']), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                    ],
                  ),
                  if (registration)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text(
                        'One-time fee to add this vehicle to JMR. Our team approves it after the payment is confirmed.',
                        style: TextStyle(color: kMuted, fontSize: 12),
                      ),
                    ),
                  if (widget.document != null)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text(
                        'Government fees or insurance premium, if any, are quoted by our team separately.',
                        style: TextStyle(color: kMuted, fontSize: 12),
                      ),
                    ),
                ],
              ),
            ),
            if (payment == null) ...<Widget>[
              const SectionTitle('Pay with JMR Wallet'),
              Builder(
                builder: (BuildContext context) {
                  final num fee = num.tryParse('${_info['fee']}') ?? 0;
                  final bool enough = _walletBalance >= fee && fee > 0;
                  final num needed = (fee - _walletBalance) > 0 ? (fee - _walletBalance) : 0;
                  return SoftCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            const Icon(Icons.account_balance_wallet, color: Color(0xFF047857)),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  const Text('JMR Wallet Balance', style: TextStyle(fontWeight: FontWeight.w700)),
                                  Text(
                                    'Available: ₹${_walletBalance.toStringAsFixed(2)}',
                                    style: TextStyle(color: enough ? const Color(0xFF047857) : const Color(0xFFB42318), fontSize: 13, fontWeight: FontWeight.w600),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        if (!enough && !_busy) ...<Widget>[
                          Text(
                            'Add at least ₹${needed.toStringAsFixed(0)} to your JMR Wallet using Razorpay or Manual UPI, then pay from your wallet.',
                            style: const TextStyle(color: kMuted, fontSize: 12.5),
                          ),
                          const SizedBox(height: 12),
                          FilledButton.icon(
                            onPressed: () async {
                              await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const WalletScreen()));
                              if (mounted) {
                                setState(() => _busy = true);
                                await _load();
                              }
                            },
                            icon: const Icon(Icons.add_card_outlined),
                            label: const Text('Add Money to Wallet'),
                          ),
                        ] else
                          FilledButton.icon(
                            onPressed: _busy ? null : _payFromWallet,
                            icon: const Icon(Icons.lock_outline),
                            label: Text(_busy ? 'Please wait...' : 'Pay ${formatMoney(_info['fee'])} from Wallet'),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ] else
              _PaymentStatus(
                payment: payment,
                status: _status,
                onOpenAgain: () => openExternal(context, Uri.parse('${payment['url']}')),
                onCheck: _check,
                onRetry: () => setState(() {
                  _payment = null;
                  _status = '';
                }),
                onDone: () => Navigator.of(context).pop(true),
              ),
          ],
        ),
      ),
    );
  }
}

class _PaymentStatus extends StatelessWidget {
  const _PaymentStatus({
    required this.payment,
    required this.status,
    required this.onOpenAgain,
    required this.onCheck,
    required this.onRetry,
    required this.onDone,
  });
  final Json payment;
  final String status;
  final VoidCallback onOpenAgain;
  final VoidCallback onCheck;
  final VoidCallback onRetry;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final bool ok = status == 'success', failed = status == 'failed';
    return SoftCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Icon(
            ok ? Icons.check_circle : (failed ? Icons.error_outline : Icons.hourglass_top),
            size: 56,
            color: ok ? const Color(0xFF067647) : (failed ? const Color(0xFFB42318) : const Color(0xFFB54708)),
          ),
          const SizedBox(height: 8),
          Text(
            ok ? 'Payment successful' : (failed ? 'Payment not completed' : 'Waiting for payment'),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(
            'Reference ${text(payment['reference'])} · ${formatMoney(payment['amount'])}',
            textAlign: TextAlign.center,
            style: const TextStyle(color: kMuted),
          ),
          const SizedBox(height: 16),
          if (status == 'pending') ...<Widget>[
            const LinearProgressIndicator(),
            const SizedBox(height: 12),
            const Text('Finish paying on the payment page. This screen updates by itself once the bank confirms.', textAlign: TextAlign.center),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: onOpenAgain, child: const Text('Open payment page again')),
            TextButton(onPressed: onCheck, child: const Text('Check now')),
          ] else if (ok) ...<Widget>[
            const Text('Thank you. Your payment is confirmed and our team will start on it.', textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton(onPressed: onDone, child: const Text('Done')),
          ] else ...<Widget>[
            const Text('The payment did not go through or the link expired. No money was taken for this attempt.', textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton(onPressed: onRetry, child: const Text('Try again')),
          ],
        ],
      ),
    );
  }
}

/// Pay to JMR's UPI ID or bank account, then send the UTR and a screenshot for review.
class ManualPaymentScreen extends StatefulWidget {
  const ManualPaymentScreen({super.key, required this.vehicle, required this.info, this.renewalRequestId, this.documents, this.purpose, this.generatedRcId});
  final Json vehicle;
  final Json info;
  final String? renewalRequestId;
  final List<String>? documents;
  final String? purpose;
  final String? generatedRcId;

  @override
  State<ManualPaymentScreen> createState() => _ManualPaymentScreenState();
}

class _ManualPaymentScreenState extends State<ManualPaymentScreen> {
  final TextEditingController _utr = TextEditingController();
  DateTime _paidOn = DateTime.now();
  Uint8List? _proof;
  String? _proofMime;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _utr.dispose();
    super.dispose();
  }

  static String? _mimeOf(Uint8List b) {
    if (b.length > 8 && b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) return 'image/png';
    if (b.length > 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) return 'image/jpeg';
    if (b.length > 12 && String.fromCharCodes(b.sublist(0, 4)) == 'RIFF' && String.fromCharCodes(b.sublist(8, 12)) == 'WEBP') return 'image/webp';
    return null;
  }

  Future<void> _pick() async {
    final XFile? file = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1800, imageQuality: 85);
    if (file == null) return;
    final Uint8List bytes = await file.readAsBytes();
    final String? mime = _mimeOf(bytes);
    if (mime == null) {
      setState(() => _error = 'Choose a PNG, JPG or WebP screenshot.');
      return;
    }
    if (bytes.length > 4 * 1024 * 1024) {
      setState(() => _error = 'The screenshot must be smaller than 4 MB.');
      return;
    }
    setState(() {
      _proof = bytes;
      _proofMime = mime;
      _error = null;
    });
  }

  Future<void> _submit() async {
    if (_utr.text.trim().length < 5) {
      setState(() => _error = 'Enter the payment reference (UTR / transaction ID).');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ApiClient.instance.post('/api/customer/payments/manual', <String, dynamic>{
        if (widget.vehicle['id'] != null) 'vehicle_id': '${widget.vehicle['id']}',
        'generated_rc_id': ?widget.generatedRcId,
        'renewal_request_id': ?widget.renewalRequestId,
        'purpose': ?widget.purpose,
        if (widget.documents != null && widget.documents!.isNotEmpty) 'documents': widget.documents,
        'utr': _utr.text.trim(),
        'paid_on': isoDate(_paidOn),
        if (_proof != null && _proofMime != null)
          'proof_data_url': 'data:$_proofMime;base64,${base64Encode(_proof!)}',
      });
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final Json instructions = asMap(widget.info['instructions']);
    return Scaffold(
      appBar: redAppBar('Manual UTR payment'),
      body: PageBody(
        maxWidth: 620,
        children: <Widget>[
          if (_error != null) Notice(_error!),
          SoftCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  'Pay ${formatMoney(widget.info['fee'])} for ${text(widget.vehicle['vehicle_number'])}',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                const Text('Use these details in your UPI or banking app.', style: TextStyle(color: kMuted)),
                const SizedBox(height: 12),
                Wrap(
                  children: <Widget>[
                    Field('Payee', text(instructions['payee_name'])),
                    Field('UPI ID', text(instructions['upi_id'])),
                    Field('Bank', text(instructions['bank_name'])),
                    Field('Account number', text(instructions['account_number'])),
                    Field('IFSC', text(instructions['ifsc'])),
                  ],
                ),
                if ('${instructions['upi_id'] ?? ''}'.trim().isNotEmpty) ...<Widget>[
                  const Divider(height: 24),
                  UpiAppButtons(
                    upiId: '${instructions['upi_id']}',
                    payee: '${instructions['payee_name'] ?? ''}',
                    amount: num.tryParse('${widget.info['fee'] ?? ''}'),
                    note: 'JMR ${text(widget.vehicle['vehicle_number'])}',
                  ),
                ],
              ],
            ),
          ),
          SoftCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                TextField(
                  controller: _utr,
                  decoration: const InputDecoration(labelText: 'Payment reference (UTR / transaction ID) *', isDense: true),
                ),
                const SizedBox(height: 12),
                DateField(label: 'Paid on', value: _paidOn, onChanged: (DateTime? d) => setState(() => _paidOn = d ?? DateTime.now())),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  icon: const Icon(Icons.image_outlined),
                  label: Text(_proof == null ? 'Attach screenshot (optional)' : 'Change screenshot'),
                  onPressed: _pick,
                ),
                if (_proof != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Image.memory(_proof!, height: 200, fit: BoxFit.contain),
                  ),
                const SizedBox(height: 16),
                FilledButton(onPressed: _busy ? null : _submit, child: Text(_busy ? 'Please wait...' : 'Submit for review')),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "Dues & payments": fines due, payments waiting for confirmation, total paid, history and renewal requests.
class PaymentsPage extends StatelessWidget {
  const PaymentsPage({super.key, required this.reloadKey, required this.onChanged, required this.onOpenChallans});
  final Object reloadKey;
  final VoidCallback onChanged;
  final VoidCallback onOpenChallans;

  Future<void> _pay(BuildContext context, List<Json> vehicles) async {
    if (vehicles.isEmpty) {
      showMessage(context, 'Add a vehicle first. Payments are linked to a vehicle.');
      return;
    }
    final Json? vehicle = vehicles.length == 1
        ? vehicles.first
        : await showModalBottomSheet<Json>(
            context: context,
            showDragHandle: true,
            backgroundColor: Colors.white,
            builder: (BuildContext sheet) => SafeArea(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                children: <Widget>[
                  const Text('Which vehicle is this payment for?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  for (final Json v in vehicles)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const VehicleAvatar(size: 36),
                      title: Text(text(v['vehicle_number'])),
                      subtitle: Text(vehicleSubtitle(v)),
                      onTap: () => Navigator.of(sheet).pop(v),
                    ),
                ],
              ),
            ),
          );
    if (vehicle == null || !context.mounted) return;
    final bool? paid = await Navigator.of(context).push<bool>(MaterialPageRoute<bool>(builder: (_) => CheckoutScreen(vehicle: vehicle)));
    if (paid != null) onChanged();
  }

  void _receipt(BuildContext context, Json p) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (BuildContext sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const Text('Payment receipt', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              Wrap(
                children: <Widget>[
                  Field('Amount', formatMoney(p['amount']), width: 160),
                  Field('Status', humanize('${p['status'] ?? ''}'), width: 160),
                  Field('Reference', text(p['reference']), width: 320),
                  Field('Vehicle', text(p['vehicle_number']), width: 160),
                  Field('For', paymentLabel(p), width: 160),
                  Field('Method', humanize('${p['method'] ?? p['payment_type'] ?? ''}'), width: 160),
                  Field('Date', formatDateTime(p['created_at']), width: 160),
                  if (p['rejection_reason'] != null) Field('Reason', text(p['rejection_reason']), width: 320),
                ],
              ),
              if (p['status'] == 'success') ...<Widget>[
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () {
                    Navigator.of(sheet).pop();
                    openSecureDownload(context, transactionId: '${p['id']}');
                  },
                  icon: const Icon(Icons.picture_as_pdf_outlined),
                  label: const Text('Download Receipt (PDF)'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Loader<(Json, List<Json>, List<Json>, List<Json>)>(
      reloadKey: reloadKey,
      load: () async => (
        await ApiClient.instance.getMap('/api/customer/overview'),
        await ApiClient.instance.items('/api/customer/payments'),
        await ApiClient.instance.items('/api/customer/renewal-requests'),
        await loadMyVehicles(),
      ),
      builder: (BuildContext context, (Json, List<Json>, List<Json>, List<Json>) data, Future<void> Function() reload) {
        final Json o = data.$1;
        final List<Json> payments = data.$2, renewals = data.$3;
        return PageBody(
          maxWidth: 760,
          children: <Widget>[
            Container(
              padding: const EdgeInsets.all(18),
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: <Color>[Color(0xFFE5392B), kBrandDark], begin: Alignment.topLeft, end: Alignment.bottomRight),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Text('Paid to JMR', style: TextStyle(color: Colors.white70)),
                  Text(
                    formatMoney(o['total_paid']),
                    style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800),
                  ),
                  if ((num.tryParse('${o['pending_amount']}') ?? 0) > 0) ...<Widget>[
                    const SizedBox(height: 8),
                    Text('Waiting for confirmation: ${formatMoney(o['pending_amount'])}', style: const TextStyle(color: Colors.white)),
                  ],
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: kBrandDark),
                    onPressed: () => _pay(context, data.$4),
                    icon: const Icon(Icons.payments_outlined),
                    label: const Text('Pay JMR service fee'),
                  ),
                ],
              ),
            ),
            if (renewals.isNotEmpty) ...<Widget>[
              const SectionTitle('Renewal requests'),
              for (final Json r in renewals.take(10))
                SoftCard(
                  child: Row(
                    children: <Widget>[
                      const Icon(Icons.autorenew, color: kMuted),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text('${text(r['document_key'])} · ${text(r['vehicle_number'])}', style: const TextStyle(fontWeight: FontWeight.w700)),
                            Text(
                              <String>[
                                renewalMessage('${r['status']}'),
                                'Requested ${formatDate(r['created_at'])}',
                                if (r['payment_reference'] != null) 'Payment ${r['payment_reference']}',
                              ].where((String x) => x.isNotEmpty).join(' · '),
                              style: const TextStyle(color: kMuted, fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                      Pill(renewalTone('${r['status']}')),
                    ],
                  ),
                ),
            ],
            const SectionTitle('Payment history'),
            if (payments.isEmpty)
              const EmptyState('No payments yet.', icon: Icons.receipt_long_outlined)
            else
              for (final Json p in payments)
                SoftCard(
                  onTap: () => _receipt(context, p),
                  child: Row(
                    children: <Widget>[
                      Icon(p['payment_type'] == 'online' ? Icons.bolt_outlined : Icons.account_balance_outlined, color: kMuted),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text('${formatMoney(p['amount'])} · ${paymentLabel(p)}', style: const TextStyle(fontWeight: FontWeight.w700)),
                            Text('${text(p['vehicle_number'])} · ${formatDate(p['created_at'])}', style: const TextStyle(color: kMuted, fontSize: 13)),
                          ],
                        ),
                      ),
                      if (p['payment_type'] == 'online' && p['status'] == 'pending')
                        TextButton(
                          onPressed: () async {
                            final bool ok = await runAction(context, () async {
                              final Json r = asMap(await ApiClient.instance.post('/api/customer/payments/${p['id']}/refresh'));
                              if (context.mounted) showMessage(context, 'Status: ${humanize('${r['status']}')}');
                            });
                            if (ok) onChanged();
                          },
                          child: const Text('Check'),
                        ),
                      Pill(statusTone(p['status'])),
                    ],
                  ),
                ),
          ],
        );
      },
    );
  }
}

/// What a payment was for: the registration fee, a renewal, or the JMR service fee.
String paymentLabel(Json p) {
  if (p['purpose'] == 'registration') return 'Registration fee';
  if (p['purpose'] == 'rc_download') return 'RC download';
  if (p['purpose'] == 'dl_download') return 'DL download';
  if (p['document'] != null && '${p['document']}'.isNotEmpty) return '${p['document']} renewal';
  return 'Service fee';
}
