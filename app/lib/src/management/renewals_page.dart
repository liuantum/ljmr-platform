import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/session.dart';
import '../core/widgets.dart';
import 'messaging.dart';

const List<(String, String)> kRenewalStatuses = <(String, String)>[
  ('new', 'New'),
  ('assigned', 'Assigned'),
  ('in_progress', 'In progress'),
  ('completed', 'Completed'),
  ('declined', 'Declined'),
];

/// Filters for the renewal queue: (key, label).
const List<(String, String)> _kQueueFilters = <(String, String)>[
  ('open', 'Open'),
  ('payment_pending', 'Payment to verify'),
  ('in_progress', 'In progress'),
  ('completed', 'Completed'),
  ('declined', 'Declined'),
  ('all', 'All'),
];

bool _isOpen(Json r) => <String>['new', 'assigned', 'in_progress'].contains('${r['status']}');
bool _paymentPending(Json r) => _isOpen(r) && r['payment_status'] == 'pending';

/// Status pill for a request, showing "Payment to verify" while a manual payment awaits review.
Tone _requestTone(Json r) {
  if (_paymentPending(r)) return Tone.warn('Payment to verify');
  switch ('${r['status']}') {
    case 'new':
      return Tone.warn('New · paid');
    case 'assigned':
      return Tone.neutral('Assigned');
    case 'in_progress':
      return Tone.neutral('In progress');
    case 'completed':
      return Tone.good('Completed');
    case 'declined':
      return Tone.bad('Declined');
  }
  return statusTone(r['status']);
}

/// Renewals customers have paid for, grouped by customer, then vehicle, then document.
/// Admin sees all and can assign; staff see unassigned ones and their own.
class RenewalRequestsPage extends StatefulWidget {
  const RenewalRequestsPage({super.key, required this.account});
  final Account account;

  @override
  State<RenewalRequestsPage> createState() => _RenewalRequestsPageState();
}

class _RenewalRequestsPageState extends State<RenewalRequestsPage> {
  int _reload = 0;
  String _filter = 'open';
  String? _customerId;
  final TextEditingController _search = TextEditingController();
  List<Json> _staff = <Json>[];

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() {}));
    if (widget.account.isAdmin) {
      ApiClient.instance
          .items('/api/team')
          .then((List<Json> t) {
            if (mounted) setState(() => _staff = t.where((Json x) => x['role'] == 'staff' && x['status'] == 'active').toList());
          })
          .catchError((Object _) {});
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _update(Json item, {String? status, String? staffId, String? note, String? newExpiry}) async {
    final bool ok = await runAction(
      context,
      () => ApiClient.instance.patch('/api/renewal-requests/${item['id']}', <String, dynamic>{
        'status': status ?? item['status'],
        'assigned_staff_id': ?staffId,
        'staff_note': ?note,
        'new_expiry': ?newExpiry,
      }),
      success: 'Request updated.',
    );
    if (ok) setState(() => _reload++);
  }

  /// Marks a request completed, optionally recording the renewed document's new expiry date on the vehicle.
  Future<void> _complete(Json r) async {
    DateTime? picked;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => StatefulBuilder(
        builder: (BuildContext ctx, StateSetter setDialog) => AlertDialog(
          title: Text('Complete ${text(r['document_key'])} renewal'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text('${text(r['vehicle_number'])} · ${text(r['customer_name'])}'),
                const SizedBox(height: 4),
                Text('Current expiry: ${formatDate(r['expires_on'])}', style: const TextStyle(color: kMuted)),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: () async {
                    final DateTime now = DateTime.now();
                    final DateTime? d = await showDatePicker(
                      context: ctx,
                      initialDate: now.add(const Duration(days: 365)),
                      firstDate: DateTime(now.year - 1),
                      lastDate: DateTime(now.year + 30),
                      helpText: 'New expiry date',
                    );
                    if (d != null) setDialog(() => picked = d);
                  },
                  icon: const Icon(Icons.event),
                  label: Text(picked == null ? 'Set new expiry date (recommended)' : 'New expiry: ${formatDate(isoDate(picked!))}'),
                ),
                const SizedBox(height: 8),
                const Text(
                  'The new date is saved on the vehicle so the customer sees the document as valid.',
                  style: TextStyle(color: kMuted, fontSize: 12),
                ),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Mark completed')),
          ],
        ),
      ),
    );
    if (confirmed == true && mounted) await _update(r, status: 'completed', newExpiry: picked == null ? null : isoDate(picked!));
  }

  Future<void> _reviewPayment(Json r, String action) async {
    String? reason;
    if (action == 'reject') {
      reason = await promptText(context, 'Reject payment', label: 'Reason shown to the customer', lines: 2);
      if (reason == null) return;
    }
    if (!mounted) return;
    final bool ok = await runAction(
      context,
      () => ApiClient.instance.patch('/api/payments/${r['transaction_id']}/review', <String, dynamic>{'action': action, 'reason': ?reason}),
      success: action == 'approve' ? 'Payment approved. Renewal moved to In progress.' : 'Payment rejected.',
    );
    if (ok) setState(() => _reload++);
  }

  Widget _info(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SizedBox(width: 150, child: Text(label, style: const TextStyle(color: kMuted, fontWeight: FontWeight.w600))),
        Expanded(child: SelectableText(value)),
      ],
    ),
  );

  /// Everything about one renewal: customer, vehicle, document, payment (with proof) and notes.
  Future<void> _details(Json r) async {
    final List<dynamic> covered = r['payment_documents'] is List ? r['payment_documents'] as List<dynamic> : <dynamic>[];
    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Row(
          children: <Widget>[
            Expanded(child: Text('${text(r['document_key'])} · ${text(r['vehicle_number'])}')),
            Pill(_requestTone(r)),
          ],
        ),
        content: SizedBox(
          width: 620,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const Text('Customer', style: TextStyle(fontWeight: FontWeight.w800)),
                _info('Name', text(r['customer_name'])),
                _info('Phone', text(r['customer_phone'])),
                if ('${r['customer_email'] ?? ''}'.isNotEmpty) _info('Email', text(r['customer_email'])),
                const Divider(height: 20),
                const Text('Vehicle', style: TextStyle(fontWeight: FontWeight.w800)),
                _info('Registration no.', text(r['vehicle_number'])),
                _info('Registered owner', text(r['owner_name'])),
                if ('${r['owner_phone'] ?? ''}'.isNotEmpty) _info('Owner phone', text(r['owner_phone'])),
                _info('Make / model', <String>[text(r['maker_desc']), text(r['maker_model'])].where((String x) => x != '-').join(' · ')),
                _info('Class / fuel', <String>[text(r['vehicle_class']), text(r['fuel_type'])].where((String x) => x != '-').join(' · ')),
                _info('RTO', text(r['registering_authority'])),
                if (r['document_key'] == 'Insurance') ...<Widget>[
                  _info('Insurer', text(r['insurance_company'])),
                  _info('Policy no.', text(r['insurance_policy_no'])),
                ],
                const Divider(height: 20),
                const Text('Renewal', style: TextStyle(fontWeight: FontWeight.w800)),
                _info('Document', text(r['document_key'])),
                _info('Current expiry', r['expires_on'] == null ? 'Not on file' : formatDate(r['expires_on'])),
                _info('Requested', formatDateTime(r['created_at'])),
                _info('Last update', formatDateTime(r['updated_at'])),
                _info('Assigned to', text(r['staff_name'])),
                if ('${r['customer_note'] ?? ''}'.trim().isNotEmpty) _info('Customer note', '${r['customer_note']}'),
                if ('${r['staff_note'] ?? ''}'.trim().isNotEmpty) _info('Staff note', '${r['staff_note']}'),
                const Divider(height: 20),
                const Text('Payment', style: TextStyle(fontWeight: FontWeight.w800)),
                if (r['transaction_id'] == null)
                  const Text('No payment linked to this request.', style: TextStyle(color: kMuted))
                else ...<Widget>[
                  _info('Reference', text(r['payment_reference'])),
                  _info('Amount', '${formatMoney(r['payment_amount'])}${covered.length > 1 ? ' (covers ${covered.length} documents)' : ''}'),
                  if (covered.length > 1) _info('Paid for', covered.join(', ')),
                  _info('Status', humanize('${r['payment_status'] ?? ''}')),
                  _info('Method', r['payment_type'] == 'manual' ? 'UPI / bank transfer' : 'Online'),
                  if ('${r['payment_utr'] ?? ''}'.isNotEmpty) _info('UTR', text(r['payment_utr'])),
                  if (r['payment_paid_on'] != null) _info('Paid on', formatDate(r['payment_paid_on'])),
                  _info('Created', formatDateTime(r['payment_created_at'])),
                  if (widget.account.isAdmin && r['payment_has_proof'] == true) ...<Widget>[
                    const SizedBox(height: 8),
                    Container(
                      height: 260,
                      decoration: BoxDecoration(border: Border.all(color: const Color(0xFFE5E7EB)), borderRadius: BorderRadius.circular(8)),
                      clipBehavior: Clip.antiAlias,
                      child: FutureBuilder<Uint8List>(
                        future: ApiClient.instance.getBytes('/api/payments/${r['transaction_id']}/proof'),
                        builder: (BuildContext _, AsyncSnapshot<Uint8List> snap) {
                          if (snap.hasError) return const Center(child: Text('Could not load proof screenshot.'));
                          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                          return InteractiveViewer(child: Image.memory(snap.data!, fit: BoxFit.contain));
                        },
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Close')),
          if (widget.account.isAdmin && _paymentPending(r) && r['payment_type'] == 'manual') ...<Widget>[
            OutlinedButton(
              onPressed: () {
                Navigator.of(ctx).pop();
                _reviewPayment(r, 'reject');
              },
              child: const Text('Reject payment'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.of(ctx).pop();
                _reviewPayment(r, 'approve');
              },
              child: const Text('Approve payment'),
            ),
          ],
        ],
      ),
    );
  }

  bool _matches(Json r) {
    switch (_filter) {
      case 'open':
        if (!_isOpen(r)) return false;
      case 'payment_pending':
        if (!_paymentPending(r)) return false;
      case 'in_progress':
        if (r['status'] != 'in_progress') return false;
      case 'completed':
      case 'declined':
        if (r['status'] != _filter) return false;
    }
    if (_customerId != null && '${r['customer_id']}' != _customerId) return false;
    final String q = _search.text.trim().toLowerCase();
    if (q.isEmpty) return true;
    return <dynamic>[r['customer_name'], r['customer_phone'], r['vehicle_number'], r['owner_name'], r['document_key'], r['payment_reference'], r['payment_utr']]
        .any((dynamic x) => '${x ?? ''}'.toLowerCase().contains(q));
  }

  Widget _documentRow(Json r) {
    final bool open = _isOpen(r);
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Colors.white, border: Border.all(color: const Color(0xFFEAECF0)), borderRadius: BorderRadius.circular(10)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              const Icon(Icons.description_outlined, size: 18, color: kMuted),
              Text(text(r['document_key']), style: const TextStyle(fontWeight: FontWeight.w800)),
              Pill(_requestTone(r)),
              Pill(validityOf(r['expires_on'])),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 16,
            runSpacing: 2,
            children: <Widget>[
              Text('Expiry: ${r['expires_on'] == null ? 'not on file' : formatDate(r['expires_on'])}', style: const TextStyle(color: kMuted, fontSize: 13)),
              Text('Requested: ${formatDate(r['created_at'])}', style: const TextStyle(color: kMuted, fontSize: 13)),
              if (r['transaction_id'] != null)
                Text(
                  'Payment: ${formatMoney(r['payment_amount'])} · ${humanize('${r['payment_status'] ?? ''}')} · ${text(r['payment_reference'])}${'${r['payment_utr'] ?? ''}'.isNotEmpty ? ' · UTR ${r['payment_utr']}' : ''}',
                  style: const TextStyle(color: kMuted, fontSize: 13),
                )
              else
                const Text('No payment linked', style: TextStyle(color: kMuted, fontSize: 13)),
              if (widget.account.isAdmin) Text('Assigned: ${text(r['staff_name'])}', style: const TextStyle(color: kMuted, fontSize: 13)),
            ],
          ),
          if ('${r['customer_note'] ?? ''}'.trim().isNotEmpty) Text('Customer note: ${r['customer_note']}', style: const TextStyle(fontSize: 13)),
          if ('${r['staff_note'] ?? ''}'.trim().isNotEmpty) Text('Staff note: ${r['staff_note']}', style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              SizedBox(
                width: 180,
                child: Select<String>(
                  label: 'Status',
                  value: '${r['status']}',
                  items: kRenewalStatuses,
                  onChanged: (String? v) {
                    if (v == null || v == r['status']) return;
                    if (v == 'completed') {
                      _complete(r);
                    } else {
                      _update(r, status: v);
                    }
                  },
                ),
              ),
              if (widget.account.isAdmin)
                SizedBox(
                  width: 200,
                  child: Select<String?>(
                    label: 'Assign to',
                    value: r['assigned_staff_id'] == null ? null : '${r['assigned_staff_id']}',
                    items: <(String?, String)>[(null, 'Unassigned'), ..._staff.map((Json s) => ('${s['id']}', text(s['full_name'])))],
                    onChanged: (String? v) {
                      if (v != null) _update(r, staffId: v, status: r['status'] == 'new' ? 'assigned' : null);
                    },
                  ),
                ),
              if (open)
                FilledButton.tonalIcon(onPressed: () => _complete(r), icon: const Icon(Icons.task_alt, size: 18), label: const Text('Complete')),
              OutlinedButton.icon(onPressed: () => _details(r), icon: const Icon(Icons.info_outline, size: 18), label: const Text('Details')),
              OutlinedButton.icon(
                onPressed: () async {
                  final String? note = await promptText(context, 'Staff note', label: 'Note', initial: '${r['staff_note'] ?? ''}', lines: 3, required: false);
                  if (note != null) _update(r, note: note);
                },
                icon: const Icon(Icons.note_alt_outlined, size: 18),
                label: const Text('Note'),
              ),
              if ('${r['customer_phone'] ?? ''}'.trim().isNotEmpty)
                OutlinedButton.icon(
                  onPressed: () => showSendMessageDialog(
                    context,
                    destination: '${r['customer_phone']}',
                    message: 'Hello ${text(r['customer_name'])}, this is JMR Transport Services about your ${text(r['document_key'])} renewal for ${text(r['vehicle_number'])}.',
                  ),
                  icon: const Icon(Icons.sms_outlined, size: 18),
                  label: const Text('Message'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Loader<List<Json>>(
      reloadKey: _reload,
      load: () => ApiClient.instance.items('/api/renewal-requests'),
      builder: (BuildContext context, List<Json> all, Future<void> Function() reload) {
        // Customers that have any request, for the customer filter.
        final Map<String, String> customers = <String, String>{};
        for (final Json r in all) {
          customers['${r['customer_id']}'] = '${text(r['customer_name'])} · ${text(r['customer_phone'])}';
        }
        final List<Json> items = all.where(_matches).toList();

        // Group: customer -> vehicle -> documents (order kept from the server: open first, newest first).
        final Map<String, Map<String, List<Json>>> grouped = <String, Map<String, List<Json>>>{};
        for (final Json r in items) {
          grouped.putIfAbsent('${r['customer_id']}', () => <String, List<Json>>{}).putIfAbsent('${r['vehicle_id']}', () => <Json>[]).add(r);
        }
        final int pendingPayments = all.where(_paymentPending).length;
        final int openCount = all.where(_isOpen).length;

        return PageBody(
          children: <Widget>[
            PageTitle(
              'Renewal requests',
              subtitle: '$openCount open${pendingPayments > 0 ? ' · $pendingPayments payment${pendingPayments == 1 ? '' : 's'} to verify' : ''} · grouped by customer and vehicle.',
            ),
            Panel(
              title: '${items.length} document${items.length == 1 ? '' : 's'} · ${grouped.length} customer${grouped.length == 1 ? '' : 's'}',
              actions: <Widget>[IconButton(tooltip: 'Refresh', onPressed: () => setState(() => _reload++), icon: const Icon(Icons.refresh))],
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      for (final (String, String) f in _kQueueFilters)
                        ChoiceChip(label: Text(f.$2), selected: _filter == f.$1, onSelected: (_) => setState(() => _filter = f.$1)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: <Widget>[
                      SizedBox(
                        width: 320,
                        child: TextField(
                          controller: _search,
                          decoration: inputStyle('Search customer, phone, vehicle, UTR').copyWith(prefixIcon: const Icon(Icons.search)),
                        ),
                      ),
                      SizedBox(
                        width: 320,
                        child: Select<String?>(
                          label: 'Customer',
                          value: _customerId,
                          items: <(String?, String)>[(null, 'All customers'), ...customers.entries.map((MapEntry<String, String> e) => (e.key, e.value))],
                          onChanged: (String? v) => setState(() => _customerId = v),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (grouped.isEmpty)
                    const EmptyState('No renewal requests match these filters.', icon: Icons.autorenew)
                  else
                    for (final MapEntry<String, Map<String, List<Json>>> customer in grouped.entries)
                      _CustomerGroup(
                        first: customer.value.values.first.first,
                        vehicles: customer.value,
                        documentRow: _documentRow,
                        initiallyExpanded: grouped.length <= 5 || _customerId != null,
                      ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// One customer with their vehicles, each listing the documents being renewed.
class _CustomerGroup extends StatelessWidget {
  const _CustomerGroup({required this.first, required this.vehicles, required this.documentRow, required this.initiallyExpanded});
  final Json first;
  final Map<String, List<Json>> vehicles;
  final Widget Function(Json) documentRow;
  final bool initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final int docs = vehicles.values.fold<int>(0, (int n, List<Json> l) => n + l.length);
    final int open = vehicles.values.expand((List<Json> l) => l).where(_isOpen).length;
    return Card(
      elevation: 0,
      color: const Color(0xFFF9FAFB),
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(side: const BorderSide(color: Color(0xFFEAECF0)), borderRadius: BorderRadius.circular(12)),
      child: ExpansionTile(
        initiallyExpanded: initiallyExpanded,
        shape: const Border(),
        leading: CircleAvatar(
          backgroundColor: kBrand.withValues(alpha: 0.1),
          child: Text(text(first['customer_name']).substring(0, 1).toUpperCase(), style: const TextStyle(color: kBrand, fontWeight: FontWeight.w800)),
        ),
        title: Text(text(first['customer_name']), style: const TextStyle(fontWeight: FontWeight.w800)),
        subtitle: Text(
          <String>[
            text(first['customer_phone']),
            if ('${first['customer_email'] ?? ''}'.isNotEmpty) '${first['customer_email']}',
            '${vehicles.length} vehicle${vehicles.length == 1 ? '' : 's'} · $docs document${docs == 1 ? '' : 's'}${open > 0 ? ' · $open open' : ''}',
          ].join(' · '),
          style: const TextStyle(color: kMuted, fontSize: 13),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        children: <Widget>[
          for (final List<Json> docsForVehicle in vehicles.values)
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: const Color(0xFFF2F4F7), borderRadius: BorderRadius.circular(10)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      const Icon(Icons.directions_car_outlined, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          <String>[
                            text(docsForVehicle.first['vehicle_number']),
                            text(docsForVehicle.first['owner_name']),
                            <String>[text(docsForVehicle.first['maker_desc']), text(docsForVehicle.first['maker_model'])].where((String x) => x != '-').join(' '),
                          ].where((String x) => x.isNotEmpty && x != '-').join(' · '),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      Text('${docsForVehicle.length} doc${docsForVehicle.length == 1 ? '' : 's'}', style: const TextStyle(color: kMuted, fontSize: 12)),
                    ],
                  ),
                  for (final Json r in docsForVehicle) documentRow(r),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Documents expiring soon or recently expired across the vehicles the user can see.
class RemindersPage extends StatefulWidget {
  const RemindersPage({super.key});

  @override
  State<RemindersPage> createState() => _RemindersPageState();
}

class _RemindersPageState extends State<RemindersPage> {
  String _window = 'soon';

  @override
  Widget build(BuildContext context) {
    return Loader<List<Json>>(
      load: () => ApiClient.instance.items('/api/reminders'),
      builder: (BuildContext context, List<Json> all, Future<void> Function() reload) {
        final List<Json> items = all.where((Json r) {
          final int days = int.tryParse('${r['days_left']}') ?? 0;
          switch (_window) {
            case 'expired':
              return days < 0;
            case 'week':
              return days >= 0 && days <= 7;
            default:
              return days >= 0 && days <= 30;
          }
        }).toList();
        return PageBody(
          children: <Widget>[
            const PageTitle('Renewal reminders', subtitle: 'Document dates from 30 days ago to 60 days ahead.'),
            Panel(
              title: '${items.length} document${items.length == 1 ? '' : 's'}',
              actions: <Widget>[
                SegmentedButton<String>(
                  segments: const <ButtonSegment<String>>[
                    ButtonSegment<String>(value: 'week', label: Text('7 days')),
                    ButtonSegment<String>(value: 'soon', label: Text('30 days')),
                    ButtonSegment<String>(value: 'expired', label: Text('Expired')),
                  ],
                  selected: <String>{_window},
                  onSelectionChanged: (Set<String> v) => setState(() => _window = v.first),
                ),
              ],
              child: items.isEmpty
                  ? const EmptyState('Nothing in this window.', icon: Icons.event_available_outlined)
                  : RecordTable(
                      columns: const <String>['Vehicle', 'Owner', 'Document', 'Expires', 'Days left', ''],
                      rows: items.map((Json r) {
                        final int days = int.tryParse('${r['days_left']}') ?? 0;
                        return <Widget>[
                          Text(text(r['vehicle_number']), style: const TextStyle(fontWeight: FontWeight.w700)),
                          Text(text(r['owner_name'])),
                          Text(text(r['document_key'])),
                          Text(formatDate(r['expires_on'])),
                          Pill(days < 0 ? Tone.bad('${-days} days ago') : (days <= 7 ? Tone.warn('$days days') : Tone.neutral('$days days'))),
                          '${r['owner_phone'] ?? ''}'.trim().isEmpty
                              ? const Text('No phone', style: TextStyle(color: kMuted))
                              : TextButton.icon(
                                  onPressed: () => showSendMessageDialog(
                                    context,
                                    destination: '${r['owner_phone']}',
                                    message:
                                        'Hello ${text(r['owner_name'])}, ${text(r['document_key'])} for vehicle ${text(r['vehicle_number'])} ${days < 0 ? 'expired on' : 'expires on'} ${formatDate(r['expires_on'])}. Please contact JMR Transport Services to renew.',
                                  ),
                                  icon: const Icon(Icons.send_outlined, size: 16),
                                  label: const Text('Remind'),
                                ),
                        ];
                      }).toList(),
                    ),
            ),
          ],
        );
      },
    );
  }
}
