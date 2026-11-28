import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/downloads.dart';
import '../core/format.dart';
import '../core/widgets.dart';
import 'checkout.dart';
import 'licence_page.dart';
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
              SoftCard(
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.badge_outlined, color: kBrand),
                  title: const Text('My driving licence', style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: const Text('Your licence is kept separately from your vehicles. Add your photo and signature for the JMR Licence Card.'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const MyLicenceScreen())),
                ),
              ),
              const SectionTitle('Official Documents'),
              SoftCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    const Text(
                      'Official government-format digital RC and DL cards generated from your verified vehicle records.',
                      style: TextStyle(color: kMuted, fontSize: 13),
                    ),
                    const SizedBox(height: 16),
                    if ('${v['approval_status']}' == 'approved') ...<Widget>[
                      Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: <Widget>[
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF1E3A8A),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                            ),
                            icon: const Icon(Icons.badge_outlined, size: 20),
                            label: const Text('RC Document (Govt Format)'),
                            onPressed: () => openVehicleDocument(context, id, 'rc_html'),
                          ),
                          if ('${v['driving_license'] ?? ''}'.trim().isNotEmpty)
                            FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF0F766E),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                              ),
                              icon: const Icon(Icons.assignment_ind_outlined, size: 20),
                              label: const Text('DL Document (Govt Format)'),
                              onPressed: () => openVehicleDocument(context, id, 'dl_html'),
                            ),
                        ],
                      ),
                    ] else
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
