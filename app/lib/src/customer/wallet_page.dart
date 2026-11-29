import 'dart:async';

import 'package:material_ui/material_ui.dart' hide Text;

import '../core/api.dart';
import '../core/downloads.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/widgets.dart';
import 'ui.dart';

/// Customer Wallet: view balance, top up via online payment link, and inspect credit/debit history.
class WalletScreen extends StatefulWidget {
  const WalletScreen({super.key});

  @override
  State<WalletScreen> createState() => _WalletScreenState();
}

class _WalletScreenState extends State<WalletScreen> with WidgetsBindingObserver {
  final TextEditingController _amount = TextEditingController(text: '100');
  final TextEditingController _utr = TextEditingController();
  bool _loading = true;
  bool _busy = false;
  bool _manualMode = false;
  String? _error;
  num _balance = 0;
  Json _paymentInfo = <String, dynamic>{};
  List<Json> _txs = <Json>[];
  Json? _pendingTopup;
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
    _amount.dispose();
    _utr.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _pendingTopup != null) _checkTopup();
  }

  Future<void> _load() async {
    try {
      final Json data = await ApiClient.instance.getMap('/api/customer/wallet');
      final Json info = await ApiClient.instance.getMap('/api/settings/payment-info').catchError((Object _) => <String, dynamic>{});
      if (!mounted) return;
      setState(() {
        _balance = num.tryParse('${data['balance']}') ?? 0;
        _txs = ((data['transactions'] as List<dynamic>?) ?? const <dynamic>[]).map(asMap).toList();
        _paymentInfo = info;
        _manualMode = asMap(info['gateway'])['enabled'] != true;
        _loading = false;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _loading = false;
      });
    }
  }

  Future<void> _topup() async {
    final num? amt = num.tryParse(_amount.text.trim());
    if (amt == null || amt < 10 || amt > 50000) {
      setState(() => _error = 'Enter an amount between ₹10 and ₹50,000.');
      return;
    }
    if (_manualMode) {
      if (_utr.text.trim().length < 5) {
        setState(() => _error = 'Enter a valid UTR / transaction reference.');
        return;
      }
      setState(() {
        _busy = true;
        _error = null;
      });
      try {
        await ApiClient.instance.post('/api/customer/wallet/topup-manual', <String, dynamic>{
          'amount': amt,
          'utr': _utr.text.trim(),
        });
        if (!mounted) return;
        _utr.clear();
        showMessage(context, 'Manual top-up UTR submitted. Your wallet will be credited once approved.');
      } on ApiException catch (error) {
        if (mounted) setState(() => _error = error.message);
      } finally {
        if (mounted) setState(() => _busy = false);
      }
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final Json r = asMap(await ApiClient.instance.post('/api/customer/wallet/topup', <String, dynamic>{'amount': amt}));
      setState(() {
        _pendingTopup = r;
        _checks = 0;
      });
      if (mounted) await openExternal(context, Uri.parse('${r['url']}'));
      _poll?.cancel();
      _poll = Timer.periodic(const Duration(seconds: 5), (_) => _checkTopup());
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _checkTopup() async {
    final Json? p = _pendingTopup;
    if (p == null) return;
    _checks++;
    try {
      final Json r = asMap(await ApiClient.instance.post('/api/customer/payments/${p['transaction_id']}/refresh'));
      if (!mounted) return;
      if ('${r['status']}' == 'success') {
        _poll?.cancel();
        setState(() => _pendingTopup = null);
        await _load();
        if (mounted) showMessage(context, 'Wallet topped up successfully!');
      } else if ('${r['status']}' != 'pending' || _checks > 60) {
        _poll?.cancel();
        setState(() => _pendingTopup = null);
      }
    } catch (_) {
      // ignore transient check failures
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: redAppBar('JMR Wallet'),
      body: RefreshIndicator(
        onRefresh: _load,
        child: PageBody(
        maxWidth: 720,
        children: <Widget>[
          if (_error != null) Notice(_error!),
          SoftCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const Text('Available Wallet Balance', style: TextStyle(color: kMuted, fontSize: 13, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                Text(
                  '₹${_balance.toStringAsFixed(2)}',
                  style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900, color: kBrand),
                ),
                const SizedBox(height: 12),
                const Text('Use your wallet for instant ₹25 RC & DL PDF downloads without waiting.', style: TextStyle(color: kMuted, fontSize: 13)),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    for (final int preset in const <int>[50, 100, 250, 500])
                      ChoiceChip(
                        label: Text('₹$preset'),
                        selected: _amount.text.trim() == '$preset',
                        onSelected: (_) => setState(() => _amount.text = '$preset'),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: <Widget>[
                    ChoiceChip(
                      label: const Text('Pay Online'),
                      selected: !_manualMode,
                      onSelected: asMap(_paymentInfo['gateway'])['enabled'] == true ? (_) => setState(() => _manualMode = false) : null,
                    ),
                    ChoiceChip(
                      label: const Text('Manual UPI / Bank'),
                      selected: _manualMode,
                      onSelected: _paymentInfo['manual_enabled'] != false ? (_) => setState(() => _manualMode = true) : null,
                    ),
                  ],
                ),
                if (_manualMode) ...<Widget>[
                  const SizedBox(height: 10),
                  if ('${asMap(_paymentInfo['instructions'])['upi_id'] ?? ''}'.isNotEmpty)
                    Text('UPI ID: ${asMap(_paymentInfo['instructions'])['upi_id']}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  if ('${asMap(_paymentInfo['instructions'])['account_number'] ?? ''}'.isNotEmpty)
                    Text(
                      'Bank: ${asMap(_paymentInfo['instructions'])['bank_name']} · A/C: ${asMap(_paymentInfo['instructions'])['account_number']} · IFSC: ${asMap(_paymentInfo['instructions'])['ifsc']}',
                      style: const TextStyle(fontSize: 12, color: kMuted),
                    ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _utr,
                    decoration: inputStyle('UTR / Transaction Reference'),
                  ),
                ],
                const SizedBox(height: 12),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: TextField(
                        controller: _amount,
                        keyboardType: TextInputType.number,
                        decoration: inputStyle('Top-up amount (INR)', helper: 'Min ₹10 · Max ₹50,000'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    FilledButton.icon(
                      onPressed: _busy ? null : _topup,
                      icon: const Icon(Icons.add_card_outlined),
                      label: Text(_busy ? 'Sending...' : (_manualMode ? 'Submit UTR' : 'Add Money')),
                    ),
                  ],
                ),
                if (_pendingTopup != null) ...<Widget>[
                  const SizedBox(height: 12),
                  Row(
                    children: <Widget>[
                      const Expanded(child: Text('Waiting for payment confirmation...', style: TextStyle(color: kMuted, fontSize: 13))),
                      TextButton(onPressed: _checkTopup, child: const Text('Check status')),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SectionTitle('Wallet History'),
          SoftCard(
            child: _loading
                ? const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))
                : _txs.isEmpty
                    ? const EmptyState('No wallet transactions yet.', icon: Icons.account_balance_wallet_outlined)
                    : Column(
                        children: <Widget>[
                          for (final Json t in _txs)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(
                                t['type'] == 'credit' ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded,
                                color: t['type'] == 'credit' ? const Color(0xFF047857) : kBrand,
                              ),
                              title: Text(text(t['description']), style: const TextStyle(fontWeight: FontWeight.w600)),
                              subtitle: Text('${formatDateTime(t['created_at'])} · Bal ₹${num.tryParse('${t['balance_after']}')?.toStringAsFixed(2) ?? '0.00'}'),
                              trailing: Text(
                                '${t['type'] == 'credit' ? '+' : '-'}₹${num.tryParse('${t['amount']}')?.toStringAsFixed(2) ?? '0.00'}',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: t['type'] == 'credit' ? const Color(0xFF047857) : const Color(0xFFB42318),
                                ),
                              ),
                            ),
                        ],
                      ),
          ),
        ],
      ),
      ),
    );
  }
}
