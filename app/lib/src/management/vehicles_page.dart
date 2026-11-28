import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/downloads.dart';
import '../core/format.dart';
import '../core/session.dart';
import '../core/widgets.dart';
import '../customer/customer_shell.dart' show VehicleFacts;
import '../core/vehicle_files.dart';
import 'customer_records.dart';
import 'fines_page.dart';
import 'vehicle_alert.dart';
import 'vehicle_form.dart';

/// Vehicle register for admin (all vehicles) and staff (vehicles assigned to them).
class ManagementVehiclesPage extends StatefulWidget {
  const ManagementVehiclesPage({super.key, required this.account, this.initialStatus = ''});
  final Account account;
  final String initialStatus;

  @override
  State<ManagementVehiclesPage> createState() => _ManagementVehiclesPageState();
}

class _ManagementVehiclesPageState extends State<ManagementVehiclesPage> {
  final TextEditingController _search = TextEditingController();
  late String _status = widget.initialStatus;
  String _filter = '';
  String? _staffFilter;
  final Set<String> _selected = <String>{};
  int _page = 1;
  int _total = 0;
  static const int _limit = 25;
  List<Json> _items = <Json>[];
  List<Json> _staff = <Json>[];
  bool _busy = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
    if (widget.account.isAdmin) {
      ApiClient.instance
          .items('/api/team')
          .then((List<Json> team) {
            if (mounted) setState(() => _staff = team.where((Json t) => t['role'] == 'staff' && t['status'] == 'active').toList());
          })
          .catchError((Object _) {});
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final Json data = await ApiClient.instance.getMap(
        '/api/vehicles',
        query: <String, String>{
          'page': '$_page',
          'limit': '$_limit',
          if (_search.text.trim().isNotEmpty) 'search': _search.text.trim(),
          if (_status.isNotEmpty) 'status': _status,
          if (_filter.isNotEmpty && _filter != 'deleted') 'filter': _filter,
          if (_filter == 'deleted') 'deleted': 'true',
          'staff_id': ?_staffFilter,
        },
      );
      setState(() {
        _selected.clear();
        _items = asMaps(data['items']);
        _total = int.tryParse('${data['total']}') ?? 0;
      });
    } on ApiException catch (error) {
      setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _open(Json vehicle) async {
    final bool? changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => ManagementVehicleDetail(account: widget.account, vehicle: vehicle, staff: _staff),
      ),
    );
    if (changed == true) _load();
  }

  Future<void> _bulkAssign() async {
    String? staffId;
    final bool? go = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => StatefulBuilder(
        builder: (BuildContext ctx, StateSetter setLocal) => AlertDialog(
          title: Text('Assign ${_selected.length} vehicle${_selected.length == 1 ? '' : 's'}'),
          content: SizedBox(
            width: 360,
            child: Select<String?>(
              label: 'Staff member',
              value: staffId,
              items: <(String?, String)>[(null, 'Unassigned'), ..._staff.map((Json s) => ('${s['id']}', text(s['full_name'])))],
              onChanged: (String? v) => setLocal(() => staffId = v),
            ),
          ),
          actions: <Widget>[
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Assign')),
          ],
        ),
      ),
    );
    if (go != true || !mounted) return;
    final bool ok = await runAction(
      context,
      () => ApiClient.instance.post('/api/vehicles/bulk-assign', <String, dynamic>{'staff_id': staffId, 'vehicle_ids': _selected.toList()}),
      success: staffId == null ? 'Vehicles unassigned.' : 'Vehicles assigned.',
    );
    if (ok) _load();
  }

  Future<void> _add() async {
    final bool? added = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => VehicleFormScreen(account: widget.account, staff: _staff),
      ),
    );
    if (added == true) {
      _load();
      if (mounted) showMessage(context, 'Vehicle added.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final int pages = (_total / _limit).ceil().clamp(1, 100000);
    return RefreshIndicator(
      onRefresh: _load,
      child: PageBody(
        children: <Widget>[
          PageTitle(
            widget.account.isAdmin ? 'Vehicles' : 'My vehicles',
            subtitle: widget.account.isAdmin ? '$_total vehicles in the register.' : '$_total vehicles assigned to you.',
          ),
          Panel(
            actions: <Widget>[FilledButton.icon(onPressed: _add, icon: const Icon(Icons.add), label: const Text('Add vehicle'))],
            title: 'Register',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    SizedBox(
                      width: 320,
                      child: TextField(
                        controller: _search,
                        decoration: inputStyle(
                          'Search number, owner or phone',
                          suffix: IconButton(
                            icon: const Icon(Icons.search),
                            onPressed: () {
                              _page = 1;
                              _load();
                            },
                          ),
                        ),
                        onSubmitted: (_) {
                          _page = 1;
                          _load();
                        },
                      ),
                    ),
                    SegmentedButton<String>(
                      segments: const <ButtonSegment<String>>[
                        ButtonSegment<String>(value: '', label: Text('All')),
                        ButtonSegment<String>(value: 'pending', label: Text('Pending')),
                        ButtonSegment<String>(value: 'approved', label: Text('Approved')),
                        ButtonSegment<String>(value: 'rejected', label: Text('Rejected')),
                      ],
                      selected: <String>{_status},
                      onSelectionChanged: (Set<String> v) {
                        _status = v.first;
                        _page = 1;
                        _load();
                      },
                    ),
                    if (widget.account.isAdmin && _staff.isNotEmpty)
                      SizedBox(
                        width: 220,
                        child: Select<String?>(
                          label: 'Staff',
                          value: _staffFilter,
                          items: <(String?, String)>[(null, 'All staff'), ..._staff.map((Json s) => ('${s['id']}', text(s['full_name'])))],
                          onChanged: (String? v) {
                            _staffFilter = v;
                            _page = 1;
                            _load();
                          },
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    for (final (String, String) f in <(String, String)>[
                      ('', 'Any date'),
                      ('expiring', 'Expiring in 30 days'),
                      ('expired', 'Expired'),
                      ('customer_added', 'Added by customers'),
                      if (widget.account.isAdmin) ('deleted', 'Deleted'),
                    ])
                      ChoiceChip(
                        label: Text(f.$2),
                        selected: _filter == f.$1,
                        onSelected: (_) {
                          _filter = f.$1;
                          _page = 1;
                          _load();
                        },
                      ),
                  ],
                ),
                if (widget.account.isAdmin && _selected.isNotEmpty)
                  Container(
                    margin: const EdgeInsets.only(top: 12),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(color: kBrand.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(8)),
                    child: Row(
                      children: <Widget>[
                        Text('${_selected.length} selected', style: const TextStyle(fontWeight: FontWeight.w700)),
                        const Spacer(),
                        TextButton(onPressed: () => setState(_selected.clear), child: const Text('Clear')),
                        FilledButton.icon(onPressed: _bulkAssign, icon: const Icon(Icons.assignment_ind_outlined), label: const Text('Assign to staff')),
                      ],
                    ),
                  ),
                const SizedBox(height: 12),
                if (_error != null) Notice(_error!),
                if (_busy && _items.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_items.isEmpty)
                  const EmptyState('No vehicles match.', icon: Icons.directions_car_outlined)
                else
                  RecordTable(
                    columns: <String>[
                      if (widget.account.isAdmin && _filter != 'deleted') '',
                      'Registration',
                      'Owner',
                      'Phone',
                      'Class',
                      'Insurance',
                      'Fitness',
                      if (widget.account.isAdmin) 'Staff',
                      'Last alert',
                      'Vahan',
                      'Approval',
                      if (_filter != 'deleted') 'Alert',
                    ],
                    rows: _items
                        .map(
                          (Json v) => <Widget>[
                            if (widget.account.isAdmin && _filter != 'deleted')
                              Checkbox(
                                value: _selected.contains('${v['id']}'),
                                onChanged: (bool? on) => setState(() => on == true ? _selected.add('${v['id']}') : _selected.remove('${v['id']}')),
                              ),
                            Text(text(v['vehicle_number']), style: const TextStyle(fontWeight: FontWeight.w700)),
                            Text(text(v['owner_name'])),
                            Text(text(v['owner_phone'])),
                            Text(text(v['vehicle_class'])),
                            Pill(_dateTone(v['insurance_valid_until'])),
                            Pill(_dateTone(v['fitness_valid_until'])),
                            if (widget.account.isAdmin) Text(text(v['assigned_staff_name'])),
                            Text(v['last_alert_at'] != null ? formatDate(v['last_alert_at']) : 'Never', style: const TextStyle(fontSize: 12, color: kMuted)),
                            Pill(vahanTone(v['perione_status'])),
                            Wrap(
                              spacing: 4,
                              children: <Widget>[
                                Pill(v['deleted_at'] != null ? Tone.bad('Deleted') : statusTone(v['approval_status'])),
                                if (v['registration_fee_status'] == 'unpaid') Pill(Tone.warn('Fee unpaid')),
                              ],
                            ),
                            if (_filter != 'deleted')
                              IconButton.filledTonal(
                                tooltip: 'Send alert now',
                                style: IconButton.styleFrom(backgroundColor: const Color(0xFFDCFCE7), foregroundColor: const Color(0xFF15803D)),
                                onPressed: () async {
                                  if (await showVehicleAlertDialog(context, vehicleId: '${v['id']}')) _load();
                                },
                                icon: const Icon(Icons.campaign_outlined, size: 20),
                              ),
                          ],
                        )
                        .toList(),
                    onTap: (int i) => _open(_items[i]),
                  ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: <Widget>[
                    Text('Page $_page of $pages', style: const TextStyle(color: kMuted)),
                    IconButton(
                      tooltip: 'Previous page',
                      onPressed: _page > 1
                          ? () {
                              _page--;
                              _load();
                            }
                          : null,
                      icon: const Icon(Icons.chevron_left),
                    ),
                    IconButton(
                      tooltip: 'Next page',
                      onPressed: _page < pages
                          ? () {
                              _page++;
                              _load();
                            }
                          : null,
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Verified / Mismatch / Not verified, from the latest PeriOne Vahan check.
  static Tone vahanTone(dynamic status) => switch ('${status ?? ''}') {
    'verified' => Tone.good('Verified'),
    'mismatched' => Tone.bad('Mismatch'),
    _ => Tone.neutral('Not verified'),
  };

  Tone _dateTone(dynamic value) {
    final Tone t = validityOf(value);
    return Tone(parseDate(value) == null ? 'Not set' : formatDate(value), t.color, t.background);
  }
}

class ManagementVehicleDetail extends StatefulWidget {
  const ManagementVehicleDetail({super.key, required this.account, required this.vehicle, this.staff = const <Json>[]});
  final Account account;
  final Json vehicle;
  final List<Json> staff;

  @override
  State<ManagementVehicleDetail> createState() => _ManagementVehicleDetailState();
}

class _ManagementVehicleDetailState extends State<ManagementVehicleDetail> {
  late Json _v = widget.vehicle;
  bool _changed = false;

  Future<void> _reload() async {
    final Json data = await ApiClient.instance.getMap('/api/vehicles', query: <String, String>{'search': '${_v['vehicle_number']}', 'limit': '5'});
    for (final Json fresh in asMaps(data['items'])) {
      if ('${fresh['id']}' == '${_v['id']}' && mounted) setState(() => _v = fresh);
    }
  }

  Future<void> _approval(String status) async {
    if (status == 'approved' &&
        _v['registration_fee_status'] == 'unpaid' &&
        !await confirm(
          context,
          'Registration fee not paid',
          'The customer has not paid the registration fee for ${_v['vehicle_number']} yet. Approve anyway (for example, paid in cash at the office)?',
          action: 'Approve anyway',
        )) {
      return;
    }
    if (!mounted) return;
    final bool ok = await runAction(
      context,
      () => ApiClient.instance.patch('/api/vehicles/${_v['id']}/approval', <String, dynamic>{'status': status}),
      success: status == 'approved' ? 'Vehicle approved.' : 'Vehicle rejected.',
    );
    if (ok) {
      _changed = true;
      await _reload();
    }
  }

  Future<void> _assign(String? staffId) async {
    final bool ok = await runAction(
      context,
      () => ApiClient.instance.patch('/api/vehicles/${_v['id']}/assignment', <String, dynamic>{'staff_id': staffId}),
      success: staffId == null ? 'Vehicle unassigned.' : 'Staff member assigned.',
    );
    if (ok) {
      _changed = true;
      await _reload();
    }
  }

  Future<void> _edit() async {
    final bool? saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => VehicleFormScreen(account: widget.account, existing: _v),
      ),
    );
    if (saved == true) {
      _changed = true;
      await _reload();
      if (mounted) showMessage(context, 'Vehicle updated.');
    }
  }

  Future<void> _delete() async {
    if (!await confirm(
      context,
      'Delete ${_v['vehicle_number']}?',
      'It disappears from lists, reminders, alerts and the public status page. You can restore it later from the Deleted filter.',
      action: 'Delete',
      destructive: true,
    )) {
      return;
    }
    if (!mounted) return;
    final bool ok = await runAction(context, () => ApiClient.instance.delete('/api/vehicles/${_v['id']}'), success: 'Vehicle deleted.');
    if (ok && mounted) Navigator.of(context).pop(true);
  }

  Future<void> _restore() async {
    final bool ok = await runAction(
      context,
      () => ApiClient.instance.post('/api/vehicles/${_v['id']}/restore', <String, dynamic>{}),
      success: 'Vehicle restored.',
    );
    if (ok && mounted) Navigator.of(context).pop(true);
  }

  Future<void> _rawVahan() async {
    try {
      final Json r = await ApiClient.instance.getMap('/api/vehicles/${_v['id']}/vahan-raw');
      if (!mounted) return;
      final String raw = const JsonEncoder.withIndent('  ').convert(r['raw_response'] ?? <String, dynamic>{});
      await showDialog<void>(
        context: context,
        builder: (BuildContext ctx) => AlertDialog(
          title: Text('Vahan response for ${_v['vehicle_number']}'),
          content: SizedBox(
            width: 640,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text('Checked ${r['vahan_checked_at'] == null ? 'never' : formatDateTime(r['vahan_checked_at'])}', style: const TextStyle(color: kMuted)),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: const Color(0xFFF2F4F7), borderRadius: BorderRadius.circular(8)),
                    child: SelectableText(raw == '{}' ? 'No Vahan response stored yet.' : raw, style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
                  ),
                ],
              ),
            ),
          ),
          actions: <Widget>[TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Close'))],
        ),
      );
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message);
    }
  }

  Future<void> _copyComplianceLink() async {
    final String url = '${ApiClient.instance.baseUrl}/vehicle-status?vehicle=${_v['vehicle_number']}';
    await Clipboard.setData(ClipboardData(text: url));
    if (mounted) showMessage(context, 'Compliance link copied to clipboard.');
  }

  Future<void> _verifyVahan() async {
    try {
      final Json res = await ApiClient.instance.post('/api/vehicles/${_v['id']}/verify-vahan', <String, dynamic>{});
      if (!mounted) return;
      final List<Json> diff = asMaps(res['diff']);
      showDialog<void>(
        context: context,
        builder: (BuildContext ctx) => AlertDialog(
          title: Row(
            children: <Widget>[
              const Icon(Icons.verified_outlined, color: kBrand),
              const SizedBox(width: 8),
              Text('Vahan Verification: ${text(res['status']).toUpperCase()}'),
            ],
          ),
          content: SizedBox(
            width: 580,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text('Matches: ${res['matchesCount']} · Mismatches: ${res['mismatchesCount']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 12),
                  Table(
                    columnWidths: const <int, TableColumnWidth>{
                      0: FlexColumnWidth(2),
                      1: FlexColumnWidth(2.5),
                      2: FlexColumnWidth(2.5),
                      3: FlexColumnWidth(1.5),
                    },
                    children: <TableRow>[
                      const TableRow(
                        children: <Widget>[
                          Padding(
                            padding: EdgeInsets.all(4),
                            child: Text('Field', style: TextStyle(fontWeight: FontWeight.bold)),
                          ),
                          Padding(
                            padding: EdgeInsets.all(4),
                            child: Text('Entered', style: TextStyle(fontWeight: FontWeight.bold)),
                          ),
                          Padding(
                            padding: EdgeInsets.all(4),
                            child: Text('Vahan', style: TextStyle(fontWeight: FontWeight.bold)),
                          ),
                          Padding(
                            padding: EdgeInsets.all(4),
                            child: Text('Status', style: TextStyle(fontWeight: FontWeight.bold)),
                          ),
                        ],
                      ),
                      ...diff.map((Json d) {
                        final String st = text(d['status']);
                        final Tone tone = st == 'match'
                            ? const Tone('Match', Color(0xFF1B5E20), Color(0xFFC8E6C9))
                            : (st == 'mismatch'
                                  ? const Tone('Mismatch', Color(0xFFB71C1C), Color(0xFFFFCDD2))
                                  : const Tone('Missing', Color(0xFF757575), Color(0xFFE0E0E0)));
                        return TableRow(
                          children: <Widget>[
                            Padding(padding: const EdgeInsets.all(4), child: Text(text(d['label']))),
                            Padding(padding: const EdgeInsets.all(4), child: Text(text(d['enteredValue']))),
                            Padding(padding: const EdgeInsets.all(4), child: Text(text(d['vahanValue']))),
                            Padding(padding: const EdgeInsets.all(4), child: Pill(tone)),
                          ],
                        );
                      }),
                    ],
                  ),
                ],
              ),
            ),
          ),
          actions: <Widget>[
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Close')),
            FilledButton.icon(
              onPressed: () async {
                Navigator.of(ctx).pop();
                final bool ok = await runAction(
                  context,
                  () => ApiClient.instance.post('/api/vehicles/${_v['id']}/accept-vahan', <String, dynamic>{}),
                  success: 'Vehicle values updated from Vahan.',
                );
                if (ok) {
                  _changed = true;
                  await _reload();
                }
              },
              icon: const Icon(Icons.check_circle_outline),
              label: const Text('Accept Vahan values'),
            ),
          ],
        ),
      );
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool approved = '${_v['approval_status']}' == 'approved';
    final bool admin = widget.account.isAdmin;
    final bool deleted = _v['deleted_at'] != null;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (!didPop) Navigator.of(context).pop(_changed);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(text(_v['vehicle_number'])),
          actions: <Widget>[
            if (!deleted)
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: const Color(0xFF15803D)),
                onPressed: () async {
                  if (await showVehicleAlertDialog(context, vehicleId: '${_v['id']}')) {
                    _changed = true;
                    await _reload();
                  }
                },
                icon: const Icon(Icons.campaign_outlined),
                label: const Text('Send alert'),
              ),
            if (!deleted) TextButton.icon(onPressed: _edit, icon: const Icon(Icons.edit_outlined), label: const Text('Edit')),
            if (admin && !deleted)
              TextButton.icon(
                onPressed: _delete,
                style: TextButton.styleFrom(foregroundColor: const Color(0xFFB42318)),
                icon: const Icon(Icons.delete_outline),
                label: const Text('Delete'),
              ),
            if (admin && deleted) FilledButton.icon(onPressed: _restore, icon: const Icon(Icons.restore), label: const Text('Restore')),
            const SizedBox(width: 8),
          ],
        ),
        body: PageBody(
          children: <Widget>[
            if (deleted) Notice('Deleted on ${formatDateTime(_v['deleted_at'])}. Restore it to use it again.'),
            Panel(
              title: 'Status',
              child: Wrap(
                spacing: 12,
                runSpacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  Pill(statusTone(_v['approval_status'])),
                  if (_v['registration_fee_status'] == 'unpaid') Pill(Tone.warn('Registration fee unpaid')),
                  if (_v['registration_fee_status'] == 'paid') Pill(Tone.good('Registration fee paid')),
                  // A deleted vehicle can only be viewed and restored.
                  if (!deleted) ...<Widget>[
                    if (admin && !approved)
                      FilledButton.icon(onPressed: () => _approval('approved'), icon: const Icon(Icons.check), label: const Text('Approve')),
                    if (admin && '${_v['approval_status']}' != 'rejected')
                      OutlinedButton.icon(onPressed: () => _approval('rejected'), icon: const Icon(Icons.close), label: const Text('Reject')),
                    if (admin)
                      SizedBox(
                        width: 260,
                        child: Select<String?>(
                          label: 'Assigned staff',
                          value: _v['assigned_staff_id'] == null ? null : '${_v['assigned_staff_id']}',
                          items: <(String?, String)>[(null, 'Unassigned'), ...widget.staff.map((Json s) => ('${s['id']}', text(s['full_name'])))],
                          onChanged: (String? v) => _assign(v),
                        ),
                      )
                    else
                      Text('Assigned to: ${text(_v['assigned_staff_name'])}'),
                    OutlinedButton.icon(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => Scaffold(
                            appBar: AppBar(title: const Text('Fines lookup')),
                            body: ManagementFinesPage(account: widget.account, initialVehicle: '${_v['vehicle_number']}'),
                          ),
                        ),
                      ),
                      icon: const Icon(Icons.gavel_outlined),
                      label: const Text('Check fines'),
                    ),
                    OutlinedButton.icon(onPressed: _copyComplianceLink, icon: const Icon(Icons.link), label: const Text('Compliance link')),
                    OutlinedButton.icon(onPressed: _verifyVahan, icon: const Icon(Icons.verified_outlined), label: const Text('Verify Vahan')),
                  ],
                  Pill(_ManagementVehiclesPageState.vahanTone(_v['perione_status'])),
                  if (admin) TextButton.icon(onPressed: _rawVahan, icon: const Icon(Icons.data_object), label: const Text('Raw Vahan response')),
                ],
              ),
            ),
            Panel(
              title: 'Downloads',
              subtitle: 'JMR information summaries (unofficial).',
              child: DownloadButtons(vehicle: _v),
            ),
            Panel(
              title: 'Document validity',
              child: ValidityList(vehicle: _v),
            ),
            Panel(
              title: 'Details',
              child: VehicleFacts(vehicle: _v, showStaff: false),
            ),
            Panel(
              title: 'Vehicle photos',
              subtitle: 'C-book (RC book) and front photo uploaded by the customer. PUC needs both; road tax needs the C-book.',
              child: VehicleUploadsReview(vehicleId: '${_v['id']}'),
            ),
            Panel(
              title: 'Files on record',
              subtitle: 'Scanned copies of the owner\'s papers. The owner sees these in their Documents.',
              child: VehicleFiles(
                vehicleId: '${_v['id']}',
                vehicleNumber: text(_v['vehicle_number']),
                canDeleteAll: true,
                allowUpload: _v['deleted_at'] == null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
