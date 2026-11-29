import 'package:material_ui/material_ui.dart' hide Text;
import 'package:url_launcher/url_launcher.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/widgets.dart';
import 'checkout.dart';
import 'ui.dart';

/// Quick action: enter a vehicle number, generate & store its RC in the table, and pay ₹25 to download the PDF.
class GetRcScreen extends StatefulWidget {
  const GetRcScreen({super.key});

  @override
  State<GetRcScreen> createState() => _GetRcScreenState();
}

class _GetRcScreenState extends State<GetRcScreen> {
  final TextEditingController _vehicleNumber = TextEditingController();
  bool _loading = true;
  bool _generating = false;
  String? _error;
  num _rcFee = 25;
  List<Json> _items = <Json>[];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _vehicleNumber.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final Json data = await ApiClient.instance.getMap('/api/customer/generated-rcs');
      if (!mounted) return;
      setState(() {
        _items = ((data['items'] as List<dynamic>?) ?? const <dynamic>[]).map(asMap).toList();
        _rcFee = (data['rc_download_fee'] as num?) ?? 25;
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

  Future<void> _generate() async {
    final String number = _vehicleNumber.text.trim().toUpperCase().replaceAll(RegExp(r'\s+'), '');
    if (number.length < 4) {
      setState(() => _error = 'Enter a valid vehicle registration number.');
      return;
    }
    setState(() {
      _generating = true;
      _error = null;
    });
    try {
      final Json res = asMap(await ApiClient.instance.post('/api/customer/generated-rcs', <String, dynamic>{'vehicle_number': number}));
      final Json item = asMap(res['item']);
      _vehicleNumber.clear();
      await _load();
      if (mounted && item.isNotEmpty) {
        showMessage(context, 'RC generated for ${item['vehicle_number']}. Tap the row to download.');
      }
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Future<void> _openGeneratedRc(Json item) async {
    final bool paid = item['paid'] == true || _rcFee <= 0;
    if (!paid) {
      final bool? payNow = await showDialog<bool>(
        context: context,
        builder: (BuildContext dialogContext) => AlertDialog(
          title: const Text('RC Download Charges'),
          content: Text(
            'A fee of ₹${_rcFee.toStringAsFixed(0)} applies to download the RC PDF for ${text(item['vehicle_number'])}.',
          ),
          actions: <Widget>[
            TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: Text('Pay ₹${_rcFee.toStringAsFixed(0)}')),
          ],
        ),
      );
      if (payNow != true || !mounted) return;
      final bool? ok = await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(
          builder: (_) => CheckoutScreen(
            vehicle: <String, dynamic>{'vehicle_number': item['vehicle_number']},
            purpose: 'rc_download',
            generatedRcId: '${item['id']}',
          ),
        ),
      );
      await _load();
      if (ok != true || !mounted) return;
    }

    try {
      final dynamic data = await ApiClient.instance.post('/api/download-links', <String, dynamic>{
        'kind': 'generated_rc',
        'generated_rc_id': '${item['id']}',
      });
      final Uri target = ApiClient.instance.uri('${(data as Map)['path']}');
      final bool opened = await launchUrl(target, mode: LaunchMode.externalApplication, webOnlyWindowName: '_blank');
      if (!opened && mounted) showMessage(context, 'Could not open the RC download.');
    } on ApiException catch (error) {
      if (mounted) showMessage(context, error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: redAppBar('Get RC'),
      body: RefreshIndicator(
        onRefresh: _load,
        child: PageBody(
        maxWidth: 760,
        children: <Widget>[
          if (_error != null) Notice(_error!),
          SoftCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const Text('Fetch Registration Certificate (RC)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text(
                  'Enter any vehicle registration number to generate its RC and save it to your table below. Download charge: ₹${_rcFee.toStringAsFixed(0)} per RC.',
                  style: const TextStyle(color: kMuted, fontSize: 13),
                ),
                const SizedBox(height: 12),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: TextField(
                        controller: _vehicleNumber,
                        textCapitalization: TextCapitalization.characters,
                        decoration: inputStyle('Vehicle number', helper: 'e.g. AP39RF9599'),
                        onSubmitted: (_) => _generating ? null : _generate(),
                      ),
                    ),
                    const SizedBox(width: 10),
                    FilledButton.icon(
                      onPressed: _generating ? null : _generate,
                      icon: _generating
                          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : const Icon(Icons.search),
                      label: Text(_generating ? 'Fetching...' : 'Get RC'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SectionTitle('Generated RC Table'),
          SoftCard(
            child: _loading
                ? const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))
                : _items.isEmpty
                    ? const EmptyState('No generated RCs yet. Enter a vehicle number above to generate one.', icon: Icons.credit_card_outlined)
                    : SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: DataTable(
                          columns: const <DataColumn>[
                            DataColumn(label: Text('Vehicle No', style: TextStyle(fontWeight: FontWeight.w700))),
                            DataColumn(label: Text('Owner', style: TextStyle(fontWeight: FontWeight.w700))),
                            DataColumn(label: Text('Model', style: TextStyle(fontWeight: FontWeight.w700))),
                            DataColumn(label: Text('Status', style: TextStyle(fontWeight: FontWeight.w700))),
                            DataColumn(label: Text('Action', style: TextStyle(fontWeight: FontWeight.w700))),
                          ],
                          rows: <DataRow>[
                            for (final Json item in _items)
                              DataRow(
                                onSelectChanged: (_) => _openGeneratedRc(item),
                                cells: <DataCell>[
                                  DataCell(Text(text(item['vehicle_number']), style: const TextStyle(fontWeight: FontWeight.w700))),
                                  DataCell(Text(text(item['owner_name']))),
                                  DataCell(Text(text(item['maker_model']))),
                                  DataCell(
                                    item['paid'] == true || _rcFee <= 0
                                        ? Pill(Tone.good('Paid'))
                                        : Pill(Tone.warn('₹${_rcFee.toStringAsFixed(0)} Due')),
                                  ),
                                  DataCell(
                                    FilledButton.tonalIcon(
                                      onPressed: () => _openGeneratedRc(item),
                                      icon: Icon(item['paid'] == true || _rcFee <= 0 ? Icons.download_outlined : Icons.lock_open_outlined, size: 18),
                                      label: Text(item['paid'] == true || _rcFee <= 0 ? 'Download' : 'Pay ₹${_rcFee.toStringAsFixed(0)}'),
                                    ),
                                  ),
                                ],
                              ),
                          ],
                        ),
                      ),
          ),
        ],
      ),
      ),
    );
  }
}
