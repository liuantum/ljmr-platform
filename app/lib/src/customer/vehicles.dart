import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/downloads.dart';
import '../core/format.dart';
import '../core/rc_fields.dart';
import '../core/widgets.dart';
import '../management/licence_lookup.dart';
import '../management/vehicle_lookup.dart';
import 'checkout.dart';
import 'documents_page.dart';
import 'ui.dart';

/// "My Vehicles": search, colour-coded status, swipe left to renew, tap for details.
class VehiclesPage extends StatefulWidget {
  const VehiclesPage({super.key, required this.reloadKey, required this.onChanged});
  final Object reloadKey;
  final VoidCallback onChanged;

  @override
  State<VehiclesPage> createState() => _VehiclesPageState();
}

class _VehiclesPageState extends State<VehiclesPage> {
  final TextEditingController _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final bool? added = await Navigator.of(context).push<bool>(MaterialPageRoute<bool>(builder: (_) => const AddVehicleScreen()));
    if (added == true) {
      widget.onChanged();
      if (mounted) showMessage(context, 'Vehicle submitted. We will review it shortly.');
    }
  }

  bool _matches(Json v, String q) {
    if (q.isEmpty) return true;
    final String hay = <dynamic>[v['vehicle_number'], v['owner_name'], v['maker_desc'], v['maker_model']].join(' ').toLowerCase().replaceAll(' ', '');
    return hay.contains(q.toLowerCase().replaceAll(' ', ''));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'add-vehicle',
        onPressed: _add,
        icon: const Icon(Icons.add),
        label: const Text('Add vehicle'),
        backgroundColor: kBrand,
        foregroundColor: Colors.white,
      ),
      body: Loader<List<Json>>(
        reloadKey: widget.reloadKey,
        load: loadMyVehicles,
        builder: (BuildContext context, List<Json> items, Future<void> Function() reload) {
          final List<Json> shown = items.where((Json v) => _matches(v, _search.text.trim())).toList();
          return PageBody(
            maxWidth: 760,
            children: <Widget>[
              TextField(
                controller: _search,
                decoration: InputDecoration(
                  hintText: 'Search by vehicle number or owner',
                  isDense: true,
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _search.text.isEmpty ? null : IconButton(tooltip: 'Clear search', icon: const Icon(Icons.close), onPressed: _search.clear),
                ),
              ),
              const SizedBox(height: 12),
              if (items.isEmpty)
                const EmptyState('No vehicles yet. Tap "Add vehicle" to track its documents.', icon: Icons.directions_car_outlined)
              else if (shown.isEmpty)
                const EmptyState('No vehicles match your search.', icon: Icons.search_off)
              else ...<Widget>[
                const Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: Text('Swipe a vehicle left to renew a document.', style: TextStyle(color: kMuted, fontSize: 12)),
                ),
                for (final Json v in shown) _GarageCard(vehicle: v, onChanged: widget.onChanged),
              ],
              const SizedBox(height: 72),
            ],
          );
        },
      ),
    );
  }
}

class _GarageCard extends StatelessWidget {
  const _GarageCard({required this.vehicle, required this.onChanged});
  final Json vehicle;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final Json v = vehicle;
    final Tone tone = vehicleTone(v);
    final String details = <String>[
      humanize('${v['fuel_type'] ?? ''}'.toLowerCase()),
      vehicleSubtitle(v),
    ].where((String s) => s.isNotEmpty && s != '-').join(' · ');
    return Dismissible(
      key: ValueKey<String>('vehicle-${v['id']}'),
      direction: DismissDirection.endToStart,
      confirmDismiss: (_) async {
        await renewVehicle(context, v, onDone: onChanged);
        return false;
      },
      background: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 24),
        alignment: Alignment.centerRight,
        decoration: BoxDecoration(color: const Color(0xFFF79009), borderRadius: BorderRadius.circular(14)),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.autorenew, color: Colors.white),
            SizedBox(width: 8),
            Text(
              'Renew',
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
      child: SoftCard(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => VehicleDetailScreen(vehicle: v, onChanged: onChanged),
          ),
        ),
        child: Row(
          children: <Widget>[
            VehicleAvatar(color: tone.color),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(text(v['vehicle_number']), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, letterSpacing: 0.3)),
                  const SizedBox(height: 2),
                  Text(text(v['owner_name']), style: const TextStyle(color: kMuted)),
                  if (details.isNotEmpty) Text(details, style: const TextStyle(color: kMuted, fontSize: 12)),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                Pill(tone),
                const SizedBox(height: 8),
                const Icon(Icons.chevron_right, color: kMuted),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Asks which document(s) to renew using checkboxes, calculates total amount, then goes directly to checkout.
/// Documents already paid for (renewal processing) are shown with their status and cannot be picked again.
/// Returns true when the customer went through checkout, so callers can reload the vehicle.
Future<bool> renewVehicle(BuildContext context, Json vehicle, {String? document, VoidCallback? onDone}) async {
  List<String>? selectedDocs;
  if (document != null) {
    final String? status = renewalStatusOf(vehicle, document);
    if (kOpenRenewalStatuses.contains(status)) {
      await showRenewalStatus(context, vehicle, document);
      return false;
    }
    selectedDocs = <String>[document];
  } else {
    final List<(String, String, int?)> docs =
        kCustomerDocuments.where((List<String> d) => showDocument(vehicle, d[1])).map((List<String> d) => (d[0], d[2], daysUntil(vehicle[d[1]]))).toList()
          ..sort(((String, String, int?) a, (String, String, int?) b) => (a.$3 ?? 99999).compareTo(b.$3 ?? 99999));

    // Fetch renewal fees for accurate live total calculation
    Map<String, dynamic> fees = <String, dynamic>{};
    try {
      final Json info = await ApiClient.instance.getMap('/api/settings/payment-info');
      fees = asMap(info['renewal_fees']);
    } catch (_) {}
    if (!context.mounted) return false;

    selectedDocs = await showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (BuildContext sheet) {
        final Set<String> checked = <String>{};
        // Auto-select expired or expiring documents that are not already being renewed.
        for (final (String, String, int?) d in docs) {
          if (d.$3 != null && d.$3! <= 30 && !renewalIsOpen(vehicle, d.$2)) {
            checked.add(d.$2);
          }
        }
        final int processing = docs.where(((String, String, int?) d) => renewalIsOpen(vehicle, d.$2)).length;

        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setModalState) {
            num totalAmount = 0;
            for (final String key in checked) {
              totalAmount += num.tryParse('${fees[key]}') ?? 500;
            }

            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text('Renew documents for ${text(vehicle['vehicle_number'])}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 4),
                    Text(
                      processing > 0
                          ? 'Documents marked Processing are already paid for and with our team. Select others to renew.'
                          : 'Select the documents you wish to renew and continue to payment.',
                      style: const TextStyle(color: kMuted, fontSize: 13),
                    ),
                    const SizedBox(height: 12),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.45),
                      child: ListView(
                        shrinkWrap: true,
                        children: <Widget>[
                          for (final (String, String, int?) d in docs)
                            Builder(
                              builder: (BuildContext context) {
                                final String? status = renewalStatusOf(vehicle, d.$2);
                                final bool open = kOpenRenewalStatuses.contains(status);
                                return CheckboxListTile(
                                  value: open ? true : checked.contains(d.$2),
                                  activeColor: open ? const Color(0xFF98A2B3) : kBrand,
                                  contentPadding: EdgeInsets.zero,
                                  enabled: !open,
                                  onChanged: open
                                      ? null
                                      : (bool? val) {
                                          setModalState(() {
                                            if (val == true) {
                                              checked.add(d.$2);
                                            } else {
                                              checked.remove(d.$2);
                                            }
                                          });
                                        },
                                  title: Row(
                                    children: <Widget>[
                                      Expanded(child: Text(d.$1, style: const TextStyle(fontWeight: FontWeight.w600))),
                                      if (open)
                                        const Text('Paid', style: TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF067647), fontSize: 13))
                                      else
                                        Text(formatMoney(fees[d.$2] ?? 500), style: const TextStyle(fontWeight: FontWeight.w700, color: kBrand, fontSize: 13)),
                                    ],
                                  ),
                                  subtitle: Wrap(
                                    spacing: 8,
                                    runSpacing: 4,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    children: <Widget>[
                                      Text(d.$3 == null ? 'Date not on file' : expiryPhrase(d.$3!), style: const TextStyle(fontSize: 12, color: kMuted)),
                                      Pill(open ? renewalTone(status) : documentTone(d.$3)),
                                    ],
                                  ),
                                );
                              },
                            ),
                        ],
                      ),
                    ),
                    const Divider(height: 24),
                    Row(
                      children: <Widget>[
                        const Expanded(
                          child: Text('Total Amount', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                        ),
                        Text(formatMoney(totalAmount), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18, color: kBrand)),
                      ],
                    ),
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      onPressed: checked.isEmpty ? null : () => Navigator.of(sheet).pop(checked.toList()),
                      icon: const Icon(Icons.arrow_forward),
                      label: Text(checked.isEmpty ? 'Select at least one document' : 'Renew now (${checked.length}) · ${formatMoney(totalAmount)}'),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  if (selectedDocs == null || selectedDocs.isEmpty || !context.mounted) return false;

  await Navigator.of(context).push<bool>(
    MaterialPageRoute<bool>(
      builder: (_) => CheckoutScreen(
        vehicle: vehicle,
        documents: selectedDocs,
        document: selectedDocs!.length == 1 ? selectedDocs.first : null,
      ),
    ),
  );
  // Reload whether or not the payment finished here: a payment confirmed a moment later
  // (or a submitted UTR) must still show as Processing instead of offering to renew again.
  onDone?.call();
  return true;
}

/// Shows where an already-paid renewal stands instead of offering to pay again.
Future<void> showRenewalStatus(BuildContext context, Json vehicle, String document) {
  final String? status = renewalStatusOf(vehicle, document);
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder: (BuildContext sheet) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(child: Text('$document renewal', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
                Pill(renewalTone(status)),
              ],
            ),
            const SizedBox(height: 4),
            Text(text(vehicle['vehicle_number']), style: const TextStyle(color: kMuted)),
            const SizedBox(height: 12),
            Text(renewalMessage(status)),
            const SizedBox(height: 8),
            const Text('You will get a notification when the status changes.', style: TextStyle(color: kMuted, fontSize: 13)),
            const SizedBox(height: 16),
            FilledButton(onPressed: () => Navigator.of(sheet).pop(), child: const Text('OK')),
          ],
        ),
      ),
    ),
  );
}

/// Vehicle details with the document expiry timeline and "Renew now". Reloads itself after a renewal.
class VehicleDetailScreen extends StatefulWidget {
  const VehicleDetailScreen({super.key, required this.vehicle, this.onChanged});
  final Json vehicle;
  final VoidCallback? onChanged;

  @override
  State<VehicleDetailScreen> createState() => _VehicleDetailScreenState();
}

class _VehicleDetailScreenState extends State<VehicleDetailScreen> {
  late Json _vehicle = widget.vehicle;

  /// Fetches this vehicle again so renewal statuses and dates are current.
  Future<void> _refresh() async {
    widget.onChanged?.call();
    try {
      final List<Json> all = await loadMyVehicles();
      final Json? fresh = all.where((Json x) => '${x['id']}' == '${_vehicle['id']}').firstOrNull;
      if (fresh != null && mounted) setState(() => _vehicle = fresh);
    } catch (_) {}
  }

  Future<void> _renew({String? document}) => renewVehicle(context, _vehicle, document: document, onDone: _refresh);

  @override
  Widget build(BuildContext context) {
    final Json v = _vehicle;
    final bool approved = '${v['approval_status']}' == 'approved';
    final String fuel = humanize('${v['fuel_type'] ?? ''}'.toLowerCase());
    final List<String> processing = openRenewals(v);
    final bool allProcessing = processing.isNotEmpty &&
        kCustomerDocuments.where((List<String> d) => showDocument(v, d[1])).every((List<String> d) => processing.contains(d[2]));

    return Scaffold(
      appBar: redAppBar('Vehicle details'),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: processing.isNotEmpty
              ? OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF175CD3),
                    side: const BorderSide(color: Color(0xFF175CD3), width: 1.5),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  onPressed: () => _renew(),
                  icon: const Icon(Icons.hourglass_top),
                  label: Text(
                    allProcessing
                        ? 'Renewal processing (${processing.length})'
                        : 'Processing (${processing.length}) · Renew others',
                  ),
                )
              : FilledButton.icon(
                  onPressed: () => _renew(),
                  icon: const Icon(Icons.autorenew),
                  label: const Text('Renew now'),
                ),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: PageBody(
          maxWidth: 760,
          children: <Widget>[
            if ('${v['registration_fee_status']}' == 'unpaid')
              RegistrationFeeBanner(
                vehicle: v,
                onPaid: () {
                  widget.onChanged?.call();
                  Navigator.of(context).maybePop();
                },
              ),
            if (processing.isNotEmpty)
              SoftCard(
                child: Row(
                  children: <Widget>[
                    const Icon(Icons.hourglass_top, color: Color(0xFF175CD3)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          const Text('Renewal in process', style: TextStyle(fontWeight: FontWeight.w800)),
                          Text(
                            '${processing.join(', ')} — paid and with our team. We will update you as it moves along.',
                            style: const TextStyle(color: kMuted, fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            SoftCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      const VehicleAvatar(size: 64),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(text(v['vehicle_number']), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: 0.3)),
                            if (vehicleSubtitle(v).isNotEmpty) Text(vehicleSubtitle(v), style: const TextStyle(color: kMuted)),
                            Text(<String>[fuel, text(v['vehicle_class'])].where((String s) => s != '-').join(' · '), style: const TextStyle(color: kMuted)),
                            const SizedBox(height: 6),
                            Pill(vehicleTone(v)),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 24),
                  Wrap(
                    children: <Widget>[
                      Field('Owner name', text(v['owner_name']), width: 150),
                      Field('Registering authority', text(v['registering_authority']), width: 150),
                    ],
                  ),
                ],
              ),
            ),
            const SectionTitle('Document expiry timeline'),
            SoftCard(
              child: _Timeline(
                vehicle: v,
                onRenew: (String doc) => _renew(document: doc),
              ),
            ),
            SectionTitle(
              'Documents',
              action: 'All documents',
              onAction: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => DocumentsScreen(initialVehicleId: '${v['id']}'))),
            ),
            SoftCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  const Text(
                    'Official government-format digital RC and DL cards generated from your verified vehicle records.',
                    style: TextStyle(color: kMuted, fontSize: 13),
                  ),
                  const SizedBox(height: 12),
                  if (approved) ...<Widget>[
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: <Widget>[
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF1E3A8A),
                            side: const BorderSide(color: Color(0xFF1E3A8A)),
                          ),
                          onPressed: () => openVehicleDocument(context, '${v['id']}', 'rc_html'),
                          icon: const Icon(Icons.badge_outlined, size: 18),
                          label: const Text('RC Document (Govt. Format)'),
                        ),
                        if ('${v['driving_license'] ?? ''}'.trim().isNotEmpty)
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFF0F766E),
                              side: const BorderSide(color: Color(0xFF0F766E)),
                            ),
                            onPressed: () => openVehicleDocument(context, '${v['id']}', 'dl_html'),
                            icon: const Icon(Icons.assignment_ind_outlined, size: 18),
                            label: const Text('DL Document (Govt. Format)'),
                          ),
                      ],
                    ),
                  ] else
                    Text('Documents are available after your vehicle is approved. Current status: ${humanize('${v['approval_status'] ?? ''}')}.'),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => DocumentsScreen(initialVehicleId: '${v['id']}'))),
                      icon: const Icon(Icons.receipt_long_outlined),
                      label: const Text('View documents and receipts'),
                    ),
                  ),
                ],
              ),
            ),
            SoftCard(
              padding: EdgeInsets.zero,
              child: ExpansionTile(
                shape: const Border(),
                title: const Text('All vehicle details', style: TextStyle(fontWeight: FontWeight.w700)),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                children: <Widget>[
                  Align(
                    alignment: Alignment.centerLeft,
                    child: VehicleFacts(vehicle: v),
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

class _Timeline extends StatelessWidget {
  const _Timeline({required this.vehicle, required this.onRenew});
  final Json vehicle;
  final ValueChanged<String> onRenew;

  @override
  Widget build(BuildContext context) {
    final String taxText = isLifetimeTax(vehicle) ? 'Lifetime tax (LTT)' : '${vehicle['tax_valid_until_text'] ?? ''}'.trim();
    // Permit and licence dates are optional extras; only show them when they are on file.
    final List<List<String>> docs = kCustomerDocuments.where((List<String> d) => showDocument(vehicle, d[1])).toList();
    return Column(
      children: <Widget>[
        for (int i = 0; i < docs.length; i++)
          Builder(
            builder: (BuildContext context) {
              final List<String> d = docs[i];
              final dynamic raw = vehicle[d[1]];
              final int? days = daysUntil(raw);
              final bool lifetimeTax = d[1] == 'tax_valid_until' && days == null && taxText.isNotEmpty;
              final String? activeStatus = renewalStatusOf(vehicle, d[2]);
              // A paid/processing renewal (or one just completed) shows its status; a declined one falls back to the date.
              final Tone tone = activeStatus != null && activeStatus != 'declined'
                  ? renewalTone(activeStatus)
                  : (lifetimeTax ? Tone.good('On record') : documentTone(days));
              final bool last = i == docs.length - 1;
              return InkWell(
                onTap: () => onRenew(d[2]),
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      SizedBox(
                        width: 40,
                        child: Column(
                          children: <Widget>[
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(color: tone.background, shape: BoxShape.circle),
                              child: Icon(Icons.description_outlined, size: 18, color: tone.color),
                            ),
                            if (!last) Expanded(child: Container(width: 2, color: const Color(0xFFEAECF0))),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(bottom: last ? 0 : 16, top: 2),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(d[0], style: const TextStyle(fontWeight: FontWeight.w700)),
                              Text(
                                lifetimeTax
                                    ? taxText
                                    : days == null
                                    ? 'Not on file'
                                    : '${formatDate(raw)}  (${days < 0 ? 'expired ${daysLabel(days)}' : daysLabel(days)})',
                                style: const TextStyle(color: kMuted, fontSize: 13),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Align(
                        alignment: Alignment.topRight,
                        child: Padding(padding: const EdgeInsets.only(top: 4), child: Pill(tone)),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}

/// Read-only vehicle details, shared by the customer and management screens:
/// owner contact, the 27 Vahan RC fields in groups, and any extra dates JMR added.
class VehicleFacts extends StatelessWidget {
  const VehicleFacts({super.key, required this.vehicle, this.showStaff = true});
  final Json vehicle;
  final bool showStaff;

  @override
  Widget build(BuildContext context) {
    return RcDetails(vehicle: vehicle, extra: <Widget>[if (showStaff) Field('Your JMR contact', text(vehicle['assigned_staff_name']), width: 230)]);
  }
}

/// Three steps: vehicle number (with PeriOne Vahan auto-fill), details and expiry dates, then review and submit.
class AddVehicleScreen extends StatefulWidget {
  const AddVehicleScreen({super.key});

  @override
  State<AddVehicleScreen> createState() => _AddVehicleScreenState();
}

class _AddVehicleScreenState extends State<AddVehicleScreen> {
  /// RC fields a customer types when Vahan is not available; JMR's Vahan check fills in the rest.
  static const List<(String, String)> _manualRc = <(String, String)>[
    ('maker_desc', 'Maker (e.g. TATA MOTORS LTD)'),
    ('maker_model', 'Model'),
    ('vehicle_class', 'Vehicle class (e.g. Goods Carrier)'),
    ('fuel_type', 'Fuel'),
  ];
  static const List<(String, String)> _rcDates = <(String, String)>[
    ('insurance_valid_until', 'Insurance valid until'),
    ('fitness_valid_until', 'Fitness valid until'),
    ('pucc_valid_until', 'PUC valid until'),
  ];

  final TextEditingController _number = TextEditingController();
  final TextEditingController _owner = TextEditingController();
  final TextEditingController _phone = TextEditingController();
  final TextEditingController _altPhone = TextEditingController();
  final TextEditingController _licence = TextEditingController();
  final TextEditingController _dob = TextEditingController();
  bool _licenceBusy = false;
  bool _licenceOk = false;
  String? _licenceNote;
  // True once the licence now in the box was fetched from Vahan; typing a different number clears it.
  bool _licenceVerified = false;
  // Vahan licence lookup not switched on by JMR: the number alone is accepted.
  bool _licenceLookupOff = false;

  /// Licence number and LMV / MCWG and TRANS validity from Vahan.
  Future<void> _fetchLicence() async {
    setState(() {
      _licenceBusy = true;
      _licenceNote = null;
    });
    try {
      final Json licence = await lookupLicence(_licence.text, _dob.text);
      setState(() {
        _licence.text = '${licence['driving_license']}';
        _licenceVerified = true;
        for (final String key in <String>['lmv_mcmg_valid_until', 'transport_valid_until']) {
          final DateTime? date = parseDate(licence[key]);
          if (date != null) _dates[key] = date;
        }
        _licenceOk = true;
        _licenceNote = licenceSummary(licence);
      });
    } on ApiException catch (error) {
      setState(() {
        _licenceOk = false;
        _licenceVerified = false;
        _licenceLookupOff = error.statusCode == 503;
        _licenceNote = _licenceLookupOff ? 'Licence lookup is not available right now. Enter your licence number and continue.' : error.message;
      });
    } finally {
      if (mounted) setState(() => _licenceBusy = false);
    }
  }
  final Map<String, TextEditingController> _rcText = <String, TextEditingController>{for (final (String, String) f in _manualRc) f.$1: TextEditingController()};
  final Map<String, DateTime?> _dates = <String, DateTime?>{
    'registration_date': null,
    'tax_valid_until': null,
    for (final (String, String) d in _rcDates) d.$1: null,
    for (final (String, String) d in kManualDates) d.$1: null,
  };
  bool _lifetimeTax = false;

  /// Registration fee for customer-added vehicles (0 when switched off).
  double _fee = 0;
  Json? _lookup;
  int _step = 0;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    ApiClient.instance
        .getMap('/api/settings/payment-info')
        .then((Json info) {
          if (mounted) setState(() => _fee = double.tryParse('${info['registration_fee'] ?? 0}') ?? 0);
        })
        .catchError((Object _) {});
  }

  @override
  void dispose() {
    for (final TextEditingController c in <TextEditingController>[_number, _owner, _phone, _altPhone, _licence, _dob, ..._rcText.values]) {
      c.dispose();
    }
    super.dispose();
  }

  String get _plate => _number.text.trim().toUpperCase().replaceAll(RegExp(r'\s+'), '');
  bool get _plateValid => RegExp(r'^[A-Z0-9-]{4,20}$').hasMatch(_plate);

  Future<void> _fetch() async {
    if (!_plateValid) {
      setState(() => _error = 'Enter a valid vehicle registration number, for example KA01AB1234.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final Json found = await lookupVehicle(_plate);
      setState(() {
        _lookup = found;
        if ('${found['owner_name'] ?? ''}'.isNotEmpty) _owner.text = '${found['owner_name']}';
        if ('${found['owner_phone'] ?? ''}'.isNotEmpty) _phone.text = '${found['owner_phone']}';
        for (final String key in _dates.keys) {
          _dates[key] = parseDate(found[key]);
        }
        for (final MapEntry<String, TextEditingController> e in _rcText.entries) {
          e.value.text = '${found[e.key] ?? ''}';
        }
        _lifetimeTax = isLifetimeTax(found);
        _step = 1;
      });
    } on ApiException catch (error) {
      setState(() => _error = '${error.message} You can still enter the details yourself.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _manual() {
    if (!_plateValid) {
      setState(() => _error = 'Enter a valid vehicle registration number, for example KA01AB1234.');
      return;
    }
    setState(() {
      _error = null;
      _lookup = null;
      _step = 1;
    });
  }

  void _toReview() {
    if (_owner.text.trim().length < 2) {
      setState(() => _error = 'Enter the registered owner name.');
      return;
    }
    final String digits = _phone.text.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 10) {
      setState(() => _error = 'Enter the owner\'s 10-digit mobile number so we can send expiry reminders.');
      return;
    }
    if (_licence.text.trim().length < 6) {
      setState(() => _error = 'Enter your driving licence number.');
      return;
    }
    if (!_licenceVerified && !_licenceLookupOff) {
      setState(() => _error = 'Fetch your driving licence from Vahan: enter your date of birth and tap "Fill from my licence".');
      return;
    }
    setState(() {
      _error = null;
      _step = 2;
    });
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final Json body = <String, dynamic>{
      // Everything Vahan returned (the 27 RC fields), then what the customer confirmed or typed on top.
      ...?_lookup,
      'vehicle_number': _plate,
      'owner_name': _owner.text.trim(),
      'owner_phone': _phone.text.trim(),
      'alternate_phone': _altPhone.text.trim(),
      'driving_license': _licence.text.trim().toUpperCase(),
      'data_source': _lookup == null ? 'manual' : 'perione',
      if (_lookup == null)
        for (final MapEntry<String, TextEditingController> e in _rcText.entries) e.key: e.value.text.trim(),
      for (final MapEntry<String, DateTime?> e in _dates.entries) e.key: e.value == null ? null : isoDate(e.value!),
      if (_lifetimeTax) 'tax_valid_until': null,
      'tax_valid_until_text': _lifetimeTax ? 'LTT' : '',
    };
    try {
      final Json created = asMap(await ApiClient.instance.post('/api/customer/vehicles', body));
      final Json vehicle = <String, dynamic>{...body, ...asMap(created['vehicle'])};
      final double fee = double.tryParse('${created['registration_fee'] ?? 0}') ?? 0;
      if (fee > 0 && mounted) {
        // The vehicle is saved; now the one-time registration fee. If they leave checkout, they can pay later from the vehicle page.
        await Navigator.of(context).push(
          MaterialPageRoute<bool>(
            builder: (_) => CheckoutScreen(vehicle: vehicle, purpose: 'registration'),
          ),
        );
      }
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _stepper() {
    final List<String> labels = <String>['Vehicle no.', 'Details', _fee > 0 ? 'Review & pay' : 'Review'];
    return Row(
      children: <Widget>[
        for (int i = 0; i < labels.length; i++) ...<Widget>[
          Expanded(
            child: Column(
              children: <Widget>[
                CircleAvatar(
                  radius: 14,
                  backgroundColor: i <= _step ? kBrand : const Color(0xFFEAECF0),
                  child: i < _step
                      ? const Icon(Icons.check, size: 16, color: Colors.white)
                      : Text(
                          '${i + 1}',
                          style: TextStyle(color: i <= _step ? Colors.white : kMuted, fontWeight: FontWeight.w700, fontSize: 13),
                        ),
                ),
                const SizedBox(height: 4),
                Text(
                  labels[i],
                  style: TextStyle(fontSize: 12, color: i <= _step ? kBrand : kMuted, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
          if (i < labels.length - 1)
            Expanded(
              child: Container(height: 2, margin: const EdgeInsets.only(bottom: 18), color: i < _step ? kBrand : const Color(0xFFEAECF0)),
            ),
        ],
      ],
    );
  }

  Widget _preview(String label, dynamic value) => Field(label, value is DateTime ? formatDate(isoDate(value)) : text(value), width: 170);

  Widget _section(String title, [String? hint]) => Padding(
    padding: const EdgeInsets.only(top: 4, bottom: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        if (hint != null) Text(hint, style: const TextStyle(color: kMuted, fontSize: 13)),
      ],
    ),
  );

  Widget _twoColumns(List<Widget> children) => LayoutBuilder(
    builder: (BuildContext context, BoxConstraints c) {
      final double w = c.maxWidth >= 480 ? (c.maxWidth - 12) / 2 : c.maxWidth;
      return Wrap(
        spacing: 12,
        runSpacing: 12,
        children: children.map((Widget x) => SizedBox(width: w, child: x)).toList(),
      );
    },
  );

  List<Widget> _stepNumber() => <Widget>[
    _section('Enter vehicle number', 'We fetch the registration details (RC) from Vahan through PeriOne.'),
    const SizedBox(height: 8),
    TextField(
      controller: _number,
      textCapitalization: TextCapitalization.characters,
      decoration: const InputDecoration(hintText: 'e.g. GJ12BT6533', isDense: true, prefixIcon: Icon(Icons.directions_car_outlined)),
      onSubmitted: (_) => _fetch(),
    ),
    const SizedBox(height: 16),
    FilledButton.icon(
      onPressed: _busy ? null : _fetch,
      icon: const Icon(Icons.cloud_download_outlined),
      label: Text(_busy ? 'Fetching...' : 'Fetch Vahan details'),
    ),
    TextButton(onPressed: _busy ? null : _manual, child: const Text('Enter details myself')),
  ];

  List<Widget> _stepDetails() {
    final Json? f = _lookup;
    return <Widget>[
      if (f != null) ...<Widget>[
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: const Color(0xFFECFDF3), borderRadius: BorderRadius.circular(10)),
          child: const Row(
            children: <Widget>[
              Icon(Icons.verified_outlined, color: Color(0xFF067647)),
              SizedBox(width: 8),
              Expanded(
                child: Text('RC details filled from Vahan. Check the owner and dates below.', style: TextStyle(color: Color(0xFF067647))),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            initiallyExpanded: true,
            title: const Text('Registration details (RC)', style: TextStyle(fontWeight: FontWeight.w800)),
            children: <Widget>[RcDetails(vehicle: f, showOwner: false, showManualDates: false)],
          ),
        ),
        const Divider(height: 24),
      ],
      _section('Owner', 'Expiry reminders go to this mobile number on WhatsApp/SMS.'),
      TextField(
        controller: _owner,
        textCapitalization: TextCapitalization.words,
        decoration: const InputDecoration(labelText: 'Owner name *', isDense: true),
      ),
      const SizedBox(height: 12),
      _twoColumns(<Widget>[
        TextField(
          controller: _phone,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(labelText: 'Mobile number *', isDense: true),
        ),
        TextField(
          controller: _altPhone,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(labelText: 'Alternate mobile (optional)', isDense: true),
        ),
      ]),
      const Divider(height: 24),
      _section('Your driving licence *', 'Required. Enter the licence number and your date of birth, then fetch it from Vahan.'),
      _twoColumns(<Widget>[
        TextField(
          controller: _licence,
          textCapitalization: TextCapitalization.characters,
          onChanged: (_) {
            if (_licenceVerified) setState(() => _licenceVerified = false);
          },
          decoration: const InputDecoration(labelText: 'Driving licence number *', isDense: true),
        ),
        TextField(
          controller: _dob,
          keyboardType: TextInputType.datetime,
          decoration: const InputDecoration(labelText: 'Date of birth (DD-MM-YYYY) *', helperText: 'Only used to look up the licence', isDense: true),
        ),
      ]),
      Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: _licenceVerified
              ? const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(Icons.verified_outlined, color: Color(0xFF067647)),
                    SizedBox(width: 6),
                    Text('Licence verified on Vahan', style: TextStyle(color: Color(0xFF067647), fontWeight: FontWeight.w600)),
                  ],
                )
              : FilledButton.tonalIcon(
                  onPressed: _licenceBusy ? null : _fetchLicence,
                  icon: _licenceBusy
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.cloud_download_outlined),
                  label: Text(_licenceBusy ? 'Looking up…' : 'Fill from my licence'),
                ),
        ),
      ),
      if (_licenceNote != null) Notice(_licenceNote!, success: _licenceOk),
      if (_licenceVerified)
        Wrap(
          children: <Widget>[
            _preview('LMV / MCWG valid until', _dates['lmv_mcmg_valid_until']),
            _preview('TRANS valid until', _dates['transport_valid_until'] ?? 'Not on this licence'),
          ],
        ),
      if (f == null) ...<Widget>[
        const Divider(height: 24),
        _section('Vehicle', 'Our team fills in the rest of the RC details from Vahan when they check your vehicle.'),
        _twoColumns(<Widget>[
          for (final (String, String) r in _manualRc)
            TextField(
              controller: _rcText[r.$1],
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(labelText: r.$2, isDense: true),
            ),
          DateField(
            label: 'Registration date',
            value: _dates['registration_date'],
            onChanged: (DateTime? v) => setState(() => _dates['registration_date'] = v),
          ),
        ]),
      ],
      const Divider(height: 24),
      _section('Document expiry dates', 'Check them against your documents. Leave any you do not have.'),
      _twoColumns(<Widget>[
        for (final (String, String) d in _rcDates) DateField(label: d.$2, value: _dates[d.$1], onChanged: (DateTime? v) => setState(() => _dates[d.$1] = v)),
        if (_lifetimeTax)
          InputDecorator(
            decoration: const InputDecoration(labelText: 'Road tax', isDense: true, prefixIcon: Icon(Icons.all_inclusive, size: 20)),
            child: const Text('Lifetime tax (LTT)'),
          )
        else
          DateField(label: 'Road tax valid until', value: _dates['tax_valid_until'], onChanged: (DateTime? v) => setState(() => _dates['tax_valid_until'] = v)),
      ]),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        value: _lifetimeTax,
        onChanged: (bool? v) => setState(() => _lifetimeTax = v ?? false),
        title: const Text('Road tax is lifetime (LTT)'),
      ),
      Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text('Permits (optional)', style: TextStyle(fontWeight: FontWeight.w700)),
          subtitle: const Text('Permit and national permit validity, if your vehicle has them.', style: TextStyle(fontSize: 12)),
          childrenPadding: const EdgeInsets.only(bottom: 8),
          children: <Widget>[
            _twoColumns(<Widget>[
              for (final (String, String) d in kManualDates)
                if (d.$1 == 'permit_valid_until' || d.$1 == 'national_permit_valid_until')
                  DateField(label: d.$2, value: _dates[d.$1], onChanged: (DateTime? v) => setState(() => _dates[d.$1] = v)),
            ]),
          ],
        ),
      ),
      const SizedBox(height: 12),
      if (_error != null) Notice(_error!),
      Row(
        children: <Widget>[
          Expanded(
            child: OutlinedButton(onPressed: () => setState(() => _step = 0), child: const Text('Back')),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: FilledButton(onPressed: _toReview, child: const Text('Continue')),
          ),
        ],
      ),
    ];
  }

  List<Widget> _stepReview() => <Widget>[
    _section(
      _fee > 0 ? 'Review and pay' : 'Review and submit',
      _fee > 0
          ? 'A one-time registration fee of ${formatMoney(_fee)} is due when you add a vehicle. Our team approves the vehicle after the payment is confirmed.'
          : 'Our team checks new vehicles before downloads are available.',
    ),
    Wrap(
      children: <Widget>[
        _preview('Vehicle number', _plate),
        _preview('Owner', _owner.text.trim()),
        _preview('Mobile', _phone.text.trim()),
        if (_altPhone.text.trim().isNotEmpty) _preview('Alternate mobile', _altPhone.text.trim()),
        _preview('Driving licence', _licence.text.trim().toUpperCase()),
        if (_lookup != null) ...<Widget>[
          _preview('Maker / model', '${_lookup!['maker_desc'] ?? ''} ${_lookup!['maker_model'] ?? ''}'.trim()),
          _preview('Vehicle class', _lookup!['vehicle_class']),
        ] else
          for (final (String, String) r in _manualRc)
            if (_rcText[r.$1]!.text.trim().isNotEmpty) _preview(r.$2.split(' (').first, _rcText[r.$1]!.text.trim()),
        for (final (String, String) d in _rcDates) _preview(d.$2, _dates[d.$1]),
        _preview('Road tax', _lifetimeTax ? 'Lifetime (LTT)' : _dates['tax_valid_until']),
        for (final (String, String) d in kManualDates)
          if (_dates[d.$1] != null) _preview(d.$2, _dates[d.$1]),
      ],
    ),
    const SizedBox(height: 12),
    if (_error != null) Notice(_error!),
    Row(
      children: <Widget>[
        Expanded(
          child: OutlinedButton(onPressed: _busy ? null : () => setState(() => _step = 1), child: const Text('Back')),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: FilledButton(
            onPressed: _busy ? null : _save,
            child: Text(_busy ? 'Submitting...' : (_fee > 0 ? 'Submit and pay ${formatMoney(_fee)}' : 'Submit vehicle')),
          ),
        ),
      ],
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _step == 0 || _busy,
      onPopInvokedWithResult: (bool didPop, Object? _) {
        if (!didPop) setState(() => _step--);
      },
      child: Scaffold(
        appBar: redAppBar('Add vehicle'),
        body: PageBody(
          maxWidth: 720,
          children: <Widget>[
            SoftCard(child: _stepper()),
            SoftCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  if (_error != null && _step == 0) Notice(_error!),
                  ...switch (_step) {
                    0 => _stepNumber(),
                    1 => _stepDetails(),
                    _ => _stepReview(),
                  },
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
