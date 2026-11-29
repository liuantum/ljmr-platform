import 'package:material_ui/material_ui.dart' hide Text;

import '../core/api.dart';
import '../core/downloads.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/widgets.dart';
import 'checkout.dart';
import 'ui.dart';

/// Official sources for the real RC and driving licence. JMR never makes copies of government documents.
final Uri kDigiLocker = Uri.parse('https://www.digilocker.gov.in/');
final Uri kParivahan = Uri.parse('https://parivahan.gov.in/');

/// Documents, per vehicle: JMR RC and DL cards and links to official copies. Receipts are under Payments.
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
      body: Loader<List<Json>>(
        reloadKey: _reload,
        load: loadMyVehicles,
        builder: (BuildContext context, List<Json> vehicles, Future<void> Function() reload) {
          if (vehicles.isEmpty) {
            return ListView(children: const <Widget>[EmptyState('Add a vehicle to see its documents here.', icon: Icons.folder_open)]);
          }
          final Json v = vehicles.firstWhere((Json x) => '${x['id']}' == _selected, orElse: () => vehicles.first);
          final String id = '${v['id']}';
          final bool hasDl = '${v['driving_license'] ?? ''}'.trim().isNotEmpty;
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
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: <Widget>[
                              _docRow(
                                icon: Icons.credit_card,
                                color: const Color(0xFF444CE7),
                                title: 'RC (Registration Certificate)',
                                tone: rcPaid ? Tone.good('Paid') : Tone.warn('₹${rcFee.toStringAsFixed(0)} Due'),
                                button: rcPaid ? 'Download RC' : 'Pay ₹${rcFee.toStringAsFixed(0)}',
                                paid: rcPaid,
                                onTap: () => _handleDocTap(v, isDl: false, paid: rcPaid, fee: rcFee),
                              ),
                              const Divider(height: 24),
                              _docRow(
                                icon: Icons.badge_outlined,
                                color: const Color(0xFF0E9384),
                                title: 'DL (Driving Licence)',
                                tone: !hasDl ? Tone.neutral('No DL') : (dlPaid ? Tone.good('Paid') : Tone.warn('₹${dlFee.toStringAsFixed(0)} Due')),
                                button: !hasDl ? 'Unavailable' : (dlPaid ? 'Download DL' : 'Pay ₹${dlFee.toStringAsFixed(0)}'),
                                paid: dlPaid,
                                onTap: hasDl ? () => _handleDocTap(v, isDl: true, paid: dlPaid, fee: dlFee) : null,
                              ),
                            ],
                          );
                        },
                      )
                    else
                      const Text('Available once our team approves this vehicle.', style: TextStyle(fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// One downloadable card: icon, name and status, with one full-width Download or Pay button.
  Widget _docRow({
    required IconData icon,
    required Color color,
    required String title,
    required Tone tone,
    required String button,
    required bool paid,
    required VoidCallback? onTap,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(color: color.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(12)),
              child: Icon(icon, color: color),
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w700))),
            Pill(tone),
          ],
        ),
        const SizedBox(height: 10),
        paid
            ? FilledButton.icon(onPressed: onTap, icon: const Icon(Icons.download_outlined, size: 18), label: Text(button))
            : FilledButton.tonalIcon(onPressed: onTap, icon: const Icon(Icons.payments_outlined, size: 18), label: Text(button)),
      ],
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
