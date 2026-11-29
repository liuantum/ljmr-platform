import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/downloads.dart';
import '../core/format.dart';
import '../core/widgets.dart';
import 'checkout.dart';
import 'ui.dart';

/// Official sources for the real RC and driving licence. JMR never makes copies of government documents.
final Uri kDigiLocker = Uri.parse('https://www.digilocker.gov.in/');
final Uri kParivahan = Uri.parse('https://parivahan.gov.in/');

/// Documents, per vehicle: JMR templates, payment receipts and links to official copies.
class DocumentsScreen extends StatefulWidget {
  const DocumentsScreen({super.key, this.initialVehicleId});
  final String? initialVehicleId;

  @override
  State<DocumentsScreen> createState() => _DocumentsScreenState();
}

class _DocumentsScreenState extends State<DocumentsScreen> {
  late String? _selected = widget.initialVehicleId;
  int _reload = 0;

  Future<void> _handleDocTap(Json v, {required bool isDl, required bool paid, required num fee}) async {
    final String id = '${v['id']}';
    final String label = isDl ? 'DL (Driving Licence)' : 'RC (Registration Certificate)';
    if (!paid) {
      final bool? payNow = await showDialog<bool>(
        context: context,
        builder: (BuildContext dialogContext) => AlertDialog(
          title: Text('$label Charges'),
          content: Text(
            'A separate fee of ₹${fee.toStringAsFixed(0)} applies to download the $label PDF for ${text(v['vehicle_number'])}.',
          ),
          actions: <Widget>[
            TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: Text('Pay ₹${fee.toStringAsFixed(0)}')),
          ],
        ),
      );
      if (payNow != true || !mounted) return;
      final bool? ok = await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(
          builder: (_) => CheckoutScreen(
            vehicle: v,
            purpose: isDl ? 'dl_download' : 'rc_download',
          ),
        ),
      );
      if (mounted) setState(() => _reload++);
      if (ok != true || !mounted) return;
    }
    if (mounted) await openVehicleDocument(context, id, isDl ? 'dl_html' : 'rc_html');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: redAppBar('Documents'),
      body: Loader<(List<Json>, List<Json>)>(
        reloadKey: _reload,
        load: () async => (await loadMyVehicles(), await ApiClient.instance.items('/api/customer/payments')),
        builder: (BuildContext context, (List<Json>, List<Json>) data, Future<void> Function() reload) {
          final List<Json> vehicles = data.$1;
          if (vehicles.isEmpty) {
            return ListView(children: const <Widget>[EmptyState('Add a vehicle to see its documents here.', icon: Icons.folder_open)]);
          }
          final Json v = vehicles.firstWhere((Json x) => '${x['id']}' == _selected, orElse: () => vehicles.first);
          final String id = '${v['id']}';
          final bool hasDl = '${v['driving_license'] ?? ''}'.trim().isNotEmpty;
          final List<Json> receipts = data.$2.where((Json p) => '${p['vehicle_id']}' == id && p['status'] == 'success').toList();
          return PageBody(
            maxWidth: 760,
            children: <Widget>[
              // Vehicle picker
              SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: <Widget>[
                    for (final Json x in vehicles)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          avatar: const Icon(Icons.directions_car_filled, size: 18),
                          label: Text(text(x['vehicle_number'])),
                          selected: '${x['id']}' == id,
                          onSelected: (_) => setState(() => _selected = '${x['id']}'),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              _status(v),
              const SectionTitle('Official Documents'),
              SoftCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    const Text(
                      'Select RC or DL below to pay and download the official digital card PDF (paid separately for RC and DL).',
                      style: TextStyle(color: kMuted, fontSize: 13),
                    ),
                    const SizedBox(height: 12),
                    if ('${v['approval_status']}' == 'approved')
                      FutureBuilder<Json>(
                        future: ApiClient.instance.getMap('/api/customer/vehicles/$id/download-status'),
                        builder: (BuildContext context, AsyncSnapshot<Json> snap) {
                          final Json status = snap.data ?? <String, dynamic>{};
                          final num rcFee = (status['rc_fee'] as num?) ?? 25;
                          final num dlFee = (status['dl_fee'] as num?) ?? 25;
                          final bool rcPaid = status['rc_paid'] == true || rcFee <= 0;
                          final bool dlPaid = status['dl_paid'] == true || dlFee <= 0;
                          return SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: DataTable(
                              columns: const <DataColumn>[
                                DataColumn(label: Text('Document', style: TextStyle(fontWeight: FontWeight.w700))),
                                DataColumn(label: Text('Charge', style: TextStyle(fontWeight: FontWeight.w700))),
                                DataColumn(label: Text('Status', style: TextStyle(fontWeight: FontWeight.w700))),
                                DataColumn(label: Text('Action', style: TextStyle(fontWeight: FontWeight.w700))),
                              ],
                              rows: <DataRow>[
                                DataRow(
                                  onSelectChanged: (_) => _handleDocTap(v, isDl: false, paid: rcPaid, fee: rcFee),
                                  cells: <DataCell>[
                                    const DataCell(Text('RC (Registration Certificate)', style: TextStyle(fontWeight: FontWeight.w600))),
                                    DataCell(Text('₹${rcFee.toStringAsFixed(0)}')),
                                    DataCell(rcPaid ? Pill(Tone.good('Paid')) : Pill(Tone.warn('₹${rcFee.toStringAsFixed(0)} Due'))),
                                    DataCell(
                                      FilledButton.tonalIcon(
                                        onPressed: () => _handleDocTap(v, isDl: false, paid: rcPaid, fee: rcFee),
                                        icon: Icon(rcPaid ? Icons.download_outlined : Icons.payments_outlined, size: 18),
                                        label: Text(rcPaid ? 'Download RC' : 'Pay ₹${rcFee.toStringAsFixed(0)}'),
                                      ),
                                    ),
                                  ],
                                ),
                                DataRow(
                                  onSelectChanged: hasDl ? (_) => _handleDocTap(v, isDl: true, paid: dlPaid, fee: dlFee) : null,
                                  cells: <DataCell>[
                                    const DataCell(Text('DL (Driving Licence)', style: TextStyle(fontWeight: FontWeight.w600))),
                                    DataCell(Text('₹${dlFee.toStringAsFixed(0)}')),
                                    DataCell(
                                      !hasDl
                                          ? Pill(Tone.neutral('No DL'))
                                          : (dlPaid ? Pill(Tone.good('Paid')) : Pill(Tone.warn('₹${dlFee.toStringAsFixed(0)} Due'))),
                                    ),
                                    DataCell(
                                      FilledButton.tonalIcon(
                                        onPressed: hasDl ? () => _handleDocTap(v, isDl: true, paid: dlPaid, fee: dlFee) : null,
                                        icon: Icon(dlPaid ? Icons.download_outlined : Icons.payments_outlined, size: 18),
                                        label: Text(!hasDl ? 'Unavailable' : (dlPaid ? 'Download DL' : 'Pay ₹${dlFee.toStringAsFixed(0)}')),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                      )
                    else
                      const Text('Available once our team approves this vehicle.', style: TextStyle(fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
              const SectionTitle('Payment Receipts'),
              SoftCard(
                child: receipts.isEmpty
                    ? const Text('No payment receipts for this vehicle yet.', style: TextStyle(color: kMuted))
                    : Column(
                        children: <Widget>[
                          for (final Json p in receipts)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(Icons.receipt_long_outlined, color: kBrand),
                              title: Text('${formatMoney(p['amount'])} · ${paymentLabel(p)}', style: const TextStyle(fontWeight: FontWeight.w600)),
                              subtitle: Text('${text(p['reference'])} · ${formatDate(p['created_at'])}'),
                              trailing: IconButton(
                                tooltip: 'Download receipt',
                                icon: const Icon(Icons.download_outlined),
                                onPressed: () => openSecureDownload(context, transactionId: '${p['id']}'),
                              ),
                            ),
                        ],
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Fee and approval status, with a Pay button while the registration fee is unpaid.
  Widget _status(Json v) {
    if ('${v['registration_fee_status']}' == 'unpaid') {
      return RegistrationFeeBanner(vehicle: v, onPaid: () => setState(() => _reload++));
    }
    if ('${v['approval_status']}' == 'pending') {
      return const Notice('Our team is checking this vehicle. JMR summaries appear here once it is approved.', success: true);
    }
    return const SizedBox.shrink();
  }
}

/// "Registration fee not paid" banner with a Pay button. Used on the vehicle page and in Documents.
class RegistrationFeeBanner extends StatelessWidget {
  const RegistrationFeeBanner({super.key, required this.vehicle, this.onPaid});
  final Json vehicle;
  final VoidCallback? onPaid;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: const Color(0xFFFEF0C7), borderRadius: BorderRadius.circular(12)),
      child: Row(
        children: <Widget>[
          const Icon(Icons.payments_outlined, color: Color(0xFFB54708)),
          const SizedBox(width: 10),
          const Expanded(
            child: Text(
              'Registration fee not paid. Pay it to get this vehicle approved.',
              style: TextStyle(color: Color(0xFF7A2E0E), fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: () async {
              await Navigator.of(context).push(
                MaterialPageRoute<bool>(
                  builder: (_) => CheckoutScreen(vehicle: vehicle, purpose: 'registration'),
                ),
              );
              onPaid?.call();
            },
            child: const Text('Pay now'),
          ),
        ],
      ),
    );
  }
}
