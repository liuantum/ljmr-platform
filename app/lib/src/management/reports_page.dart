import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/downloads.dart';
import '../core/format.dart';
import '../core/session.dart';
import '../core/widgets.dart';

class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key, required this.account});
  final Account account;

  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  String _type = 'expiring';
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
      };
      final Json res = await ApiClient.instance.getMap('/api/reports/data', query: q);
      setState(() {
        _title = text(res['title']);
        _columns = (res['columns'] as List<dynamic>? ?? <dynamic>[]).map((dynamic c) => '$c').toList();
        _rows = asMaps(res['rows']);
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
    };
    final Uri target = ApiClient.instance.uri('/api/reports/download', q);
    openExternal(context, target);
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
              const SizedBox(height: 16),
              if (_error != null) Notice(_error!),
              if (_busy)
                const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_rows.isEmpty)
                const EmptyState('No records match this report.', icon: Icons.assessment_outlined)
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
