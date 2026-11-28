import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/downloads.dart';
import '../core/format.dart';
import '../core/session.dart';
import '../core/widgets.dart';
import 'vehicle_alert.dart';
import 'vehicles_page.dart';

/// Cell colours of the compliance report (same as the PDF and Excel downloads).
const Color _kExpired = Color(0xFFFF5A5A), _kExpiring = Color(0xFFFFEB3B), _kValid = Color(0xFF81C784), _kMissing = Color(0xFFEEF2F7);

/// Fill colour for a document from its days left: red expired, yellow within 30 days, green valid, grey N/A.
Color _bandColor(dynamic daysLeft) {
  final int? d = daysLeft == null ? null : int.tryParse('$daysLeft');
  if (d == null) return _kMissing;
  return d < 0 ? _kExpired : (d <= 30 ? _kExpiring : _kValid);
}

/// 'YYYY-MM-DD' as 'DD-MM-YYYY'.
String _dmy(dynamic value) {
  final RegExpMatch? m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch('${value ?? ''}');
  return m == null ? 'N/A' : '${m[3]}-${m[2]}-${m[1]}';
}

/// "Never", "Today", "Yesterday" or "N days ago".
String _ago(dynamic value) {
  final DateTime? t = value == null ? null : DateTime.tryParse('$value');
  if (t == null) return 'Never';
  final int days = DateTime.now().difference(t.toLocal()).inDays;
  return days <= 0 ? 'Today' : (days == 1 ? 'Yesterday' : '$days days ago');
}

class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key, required this.account});
  final Account account;

  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  String _type = 'compliance';
  String _status = 'all';
  int _page = 0;
  static const int _pageSize = 100;
  final TextEditingController _search = TextEditingController();
  String? _staffId;
  final TextEditingController _from = TextEditingController();
  final TextEditingController _to = TextEditingController();

  List<Json> _staffList = <Json>[];
  bool _busy = true;
  String? _error;
  String _title = 'Report';
  List<String> _columns = <String>[];
  List<Json> _rows = <Json>[];

  @override
  void initState() {
    super.initState();
    if (widget.account.isAdmin) {
      ApiClient.instance
          .items('/api/team')
          .then((List<Json> team) {
            if (mounted) {
              setState(() {
                _staffList = team.where((Json t) => t['role'] == 'staff' && t['status'] == 'active').toList();
              });
            }
          })
          .catchError((Object _) {});
    }
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    _from.dispose();
    _to.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final Map<String, String> q = <String, String>{
        'type': _type,
        if (_staffId != null && _staffId!.isNotEmpty) 'staff_id': _staffId!,
        if (_from.text.trim().isNotEmpty) 'from': _from.text.trim(),
        if (_to.text.trim().isNotEmpty) 'to': _to.text.trim(),
        if (_type == 'compliance') 'status': _status,
        if (_type == 'compliance' && _search.text.trim().isNotEmpty) 'search': _search.text.trim(),
      };
      final Json res = await ApiClient.instance.getMap('/api/reports/data', query: q);
      setState(() {
        _title = text(res['title']);
        _columns = (res['columns'] as List<dynamic>? ?? <dynamic>[]).map((dynamic c) => '$c').toList();
        _rows = asMaps(res['rows']);
        _page = 0;
      });
    } on ApiException catch (err) {
      setState(() => _error = err.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _download(String format) {
    final Map<String, String> q = <String, String>{
      'type': _type,
      'format': format,
      if (_staffId != null && _staffId!.isNotEmpty) 'staff_id': _staffId!,
      if (_from.text.trim().isNotEmpty) 'from': _from.text.trim(),
      if (_to.text.trim().isNotEmpty) 'to': _to.text.trim(),
      if (_type == 'compliance') 'status': _status,
      if (_type == 'compliance' && _search.text.trim().isNotEmpty) 'search': _search.text.trim(),
    };
    final Uri target = ApiClient.instance.uri('/api/reports/download', q);
    openExternal(context, target);
  }

  /// Opens the full vehicle page (same as Vehicles > tap a row).
  Future<void> _openVehicle(Json r) async {
    try {
      final Json data = await ApiClient.instance.getMap('/api/vehicles', query: <String, String>{'search': '${r['vehicle_number']}', 'limit': '5'});
      final Json? v = asMaps(data['items']).where((Json x) => '${x['id']}' == '${r['id']}').firstOrNull;
      if (v == null || !mounted) return;
      final bool? changed = await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(builder: (_) => ManagementVehicleDetail(account: widget.account, vehicle: v, staff: _staffList)),
      );
      if (changed == true) _load();
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message);
    }
  }

  Future<void> _alert(Json r) async {
    if (await showVehicleAlertDialog(context, vehicleId: '${r['id']}')) _load();
  }

  /// Counts for the summary chips: vehicles with any expired document, any within 30 days (but none expired), all valid.
  (int, int, int) _counts() {
    int expired = 0, expiring = 0, valid = 0;
    for (final Json r in _rows) {
      final List<Color> c = <String>['pucc', 'insurance', 'fitness', 'permit'].map((String f) => _bandColor(r['${f}_days'])).toList();
      if (c.contains(_kExpired)) {
        expired++;
      } else if (c.contains(_kExpiring)) {
        expiring++;
      } else if (c.contains(_kValid)) {
        valid++;
      }
    }
    return (expired, expiring, valid);
  }

  Widget _legend(Color c, String label) => Row(
    mainAxisSize: MainAxisSize.min,
    children: <Widget>[
      Container(width: 14, height: 14, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3))),
      const SizedBox(width: 6),
      Text(label, style: const TextStyle(fontSize: 12, color: kMuted)),
    ],
  );

  Widget _complianceView() {
    final (int expired, int expiring, int valid) = _counts();
    final int pages = (_rows.length / _pageSize).ceil();
    final List<Json> pageRows = _rows.skip(_page * _pageSize).take(_pageSize).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Wrap(
          spacing: 16,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            Text('$_title · ${_rows.length} vehicles', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            Text('$expired expired · $expiring expiring within 30 days · $valid all valid', style: const TextStyle(color: kMuted)),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 16,
          runSpacing: 6,
          children: <Widget>[
            _legend(_kExpired, 'Expired'),
            _legend(_kExpiring, 'Expiring within 30 days'),
            _legend(_kValid, 'Valid'),
            _legend(_kMissing, 'Not on file (N/A)'),
          ],
        ),
        const SizedBox(height: 12),
        _ComplianceTable(rows: pageRows, onView: _openVehicle, onAlert: _alert),
        if (pages > 1)
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: <Widget>[
              Text('Page ${_page + 1} of $pages', style: const TextStyle(color: kMuted)),
              IconButton(tooltip: 'Previous page', onPressed: _page > 0 ? () => setState(() => _page--) : null, icon: const Icon(Icons.chevron_left)),
              IconButton(tooltip: 'Next page', onPressed: _page < pages - 1 ? () => setState(() => _page++) : null, icon: const Icon(Icons.chevron_right)),
            ],
          ),
      ],
    );
  }

  Tone _dateTone(dynamic value) {
    final Tone t = validityOf(value);
    return Tone(parseDate(value) == null ? 'Not set' : formatDate(value), t.color, t.background);
  }

  @override
  Widget build(BuildContext context) {
    return PageBody(
      children: <Widget>[
        PageTitle(
          'Reports & Analytics',
          subtitle: widget.account.isAdmin
              ? 'Download colour-coded compliance and staff performance reports.'
              : 'Download compliance reports for your assigned vehicles.',
        ),
        Panel(
          title: 'Filters & Report Type',
          actions: <Widget>[
            OutlinedButton.icon(onPressed: () => _download('csv'), icon: const Icon(Icons.table_chart_outlined), label: const Text('Export CSV')),
            const SizedBox(width: 8),
            if (_type == 'compliance') ...<Widget>[
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFF166534)),
                onPressed: () => _download('xlsx'),
                icon: const Icon(Icons.grid_on_outlined),
                label: const Text('Excel (colour-coded)'),
              ),
              const SizedBox(width: 8),
            ],
            FilledButton.icon(onPressed: () => _download('pdf'), icon: const Icon(Icons.picture_as_pdf_outlined), label: const Text('Download PDF')),
          ],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Wrap(
                spacing: 12,
                runSpacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  SegmentedButton<String>(
                    segments: const <ButtonSegment<String>>[
                      ButtonSegment<String>(value: 'compliance', label: Text('Colour-coded')),
                      ButtonSegment<String>(value: 'expiring', label: Text('Expiring (30d)')),
                      ButtonSegment<String>(value: 'expired', label: Text('Expired')),
                      ButtonSegment<String>(value: 'all', label: Text('All Vehicles')),
                      ButtonSegment<String>(value: 'staff', label: Text('Staff Performance')),
                    ],
                    selected: <String>{_type},
                    onSelectionChanged: (Set<String> s) {
                      setState(() => _type = s.first);
                      _load();
                    },
                  ),
                  if (widget.account.isAdmin && _type != 'staff')
                    SizedBox(
                      width: 200,
                      child: Select<String?>(
                        label: 'Staff member',
                        value: _staffId,
                        items: <(String?, String)>[(null, 'All staff'), ..._staffList.map((Json s) => ('${s['id']}', text(s['full_name'])))],
                        onChanged: (String? val) {
                          setState(() => _staffId = val);
                          _load();
                        },
                      ),
                    ),
                  IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh), onPressed: _load),
                ],
              ),
              if (_type == 'compliance') ...<Widget>[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    for (final (String, String) f in const <(String, String)>[
                      ('all', 'All vehicles'),
                      ('expired', 'Expired'),
                      ('expiring', 'Expiring within 30 days'),
                      ('valid', 'All valid'),
                    ])
                      ChoiceChip(
                        label: Text(f.$2),
                        selected: _status == f.$1,
                        onSelected: (_) {
                          setState(() => _status = f.$1);
                          _load();
                        },
                      ),
                    SizedBox(
                      width: 300,
                      child: TextField(
                        controller: _search,
                        textInputAction: TextInputAction.search,
                        onSubmitted: (_) => _load(),
                        decoration: inputStyle('Search vehicle, owner or phone', suffix: IconButton(icon: const Icon(Icons.search), onPressed: _load)),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              if (_error != null) Notice(_error!),
              if (_busy)
                const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_rows.isEmpty)
                const EmptyState('No records match this report.', icon: Icons.assessment_outlined)
              else if (_type == 'compliance')
                _complianceView()
              else
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text('$_title (${_rows.length} records)', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                    ),
                    if (_type == 'staff')
                      RecordTable(
                        columns: _columns,
                        rows: _rows
                            .map(
                              (Json r) => <Widget>[
                                Text(text(r['full_name']), style: const TextStyle(fontWeight: FontWeight.w700)),
                                Text(text(r['role'])),
                                Pill(statusTone(r['status'])),
                                Text('${r['vehicles_count'] ?? 0}'),
                                Text('${r['expiring_soon_count'] ?? 0}'),
                                Text('${r['expired_count'] ?? 0}'),
                                Text('${r['alerts_sent_this_month'] ?? 0}'),
                              ],
                            )
                            .toList(),
                      )
                    else
                      RecordTable(
                        columns: <String>['Registration', 'Owner', 'Phone', 'Insurance', 'Fitness', 'Tax', 'PUC', if (widget.account.isAdmin) 'Staff'],
                        rows: _rows
                            .map(
                              (Json r) => <Widget>[
                                Text(text(r['vehicle_number']), style: const TextStyle(fontWeight: FontWeight.w700)),
                                Text(text(r['owner_name'])),
                                Text(text(r['owner_phone'])),
                                Pill(_dateTone(r['insurance_valid_until'])),
                                Pill(_dateTone(r['fitness_valid_until'])),
                                Pill(_dateTone(r['tax_valid_until'])),
                                Pill(_dateTone(r['pucc_valid_until'])),
                                if (widget.account.isAdmin) Text(text(r['assigned_staff_name'])),
                              ],
                            )
                            .toList(),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The colour-coded table: each document cell is filled red (expired), yellow (within 30 days),
/// green (valid) or grey (N/A), with view and send-alert actions on every vehicle.
class _ComplianceTable extends StatelessWidget {
  const _ComplianceTable({required this.rows, required this.onView, required this.onAlert});
  final List<Json> rows;
  final ValueChanged<Json> onView;
  final ValueChanged<Json> onAlert;

  static const List<(String, double)> _columns = <(String, double)>[
    ('Vehicle Number', 130),
    ('Owner Name', 240),
    ('Phone', 120),
    ('PUC', 115),
    ('Insurance(IC)', 115),
    ('Fitness(FC)', 115),
    ('Permit', 115),
    ('Last Alert', 115),
    ('Actions', 110),
  ];
  static const BorderSide _line = BorderSide(color: Color(0xFFE5E7EB));

  // Every cell has the same fixed height so the colour fills the whole cell.
  Widget _cell(Widget child, {Color? fill, bool center = false}) => Container(
    height: 48,
    color: fill,
    alignment: center ? Alignment.center : Alignment.centerLeft,
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    child: child,
  );

  Widget _date(Json r, String field) {
    final bool has = r[field] != null && '${r[field]}'.isNotEmpty;
    return _cell(
      Text(
        has ? _dmy(r[field]) : 'N/A',
        textAlign: TextAlign.center,
        style: TextStyle(fontWeight: has ? FontWeight.w800 : FontWeight.w600, color: has ? Colors.black : const Color(0xFF64748B), fontSize: 13),
      ),
      fill: has ? _bandColor(r['${field}_days']) : _kMissing,
      center: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Table(
        columnWidths: <int, TableColumnWidth>{for (int i = 0; i < _columns.length; i++) i: FixedColumnWidth(_columns[i].$2)},
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        border: const TableBorder(horizontalInside: _line, bottom: _line, top: _line, verticalInside: BorderSide(color: Colors.white, width: 1)),
        children: <TableRow>[
          TableRow(
            decoration: const BoxDecoration(color: Color(0xFFF8FAFC)),
            children: <Widget>[
              for (int i = 0; i < _columns.length; i++)
                _cell(
                  Text(_columns[i].$1, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                  center: i >= 3 && i <= 6,
                ),
            ],
          ),
          for (final Json r in rows)
            TableRow(
              children: <Widget>[
                _cell(
                  InkWell(
                    onTap: () => onView(r),
                    child: Text(text(r['vehicle_number']), style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF4F6BED))),
                  ),
                ),
                _cell(Text(text(r['owner_name']), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13))),
                _cell(Text(text(r['owner_phone']), style: const TextStyle(fontSize: 13))),
                _date(r, 'pucc'),
                _date(r, 'insurance'),
                _date(r, 'fitness'),
                _date(r, 'permit'),
                _cell(
                  Text(
                    _ago(r['last_alert_at']),
                    style: TextStyle(fontSize: 13, color: r['last_alert_at'] == null ? const Color(0xFF9CA3AF) : const Color(0xFFDC2626)),
                  ),
                ),
                _cell(
                  Row(
                    children: <Widget>[
                      Tooltip(
                        message: 'View vehicle',
                        child: InkWell(
                          onTap: () => onView(r),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(color: const Color(0xFF8A8F98), borderRadius: BorderRadius.circular(6)),
                            child: const Icon(Icons.visibility, size: 16, color: Colors.white),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Tooltip(
                        message: 'Send alert now',
                        child: InkWell(
                          onTap: () => onAlert(r),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(color: const Color(0xFF22C55E), borderRadius: BorderRadius.circular(6)),
                            child: const Icon(Icons.chat, size: 16, color: Colors.white),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
