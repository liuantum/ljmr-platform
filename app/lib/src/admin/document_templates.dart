import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/downloads.dart';
import '../core/format.dart';
import '../core/widgets.dart';

/// Settings > Documents: Official Indian Union RC & DL Card HTML Templates.
/// Allows administrators to preview the exact HTML smart-card format and manage download availability.
class DocumentTemplatesPanel extends StatelessWidget {
  const DocumentTemplatesPanel({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: const <Widget>[
        Panel(
          title: 'Official Document Templates',
          subtitle: 'Government-standard RC Card & Driving Licence HTML templates with Ashoka emblem cutout, dynamic QR codes, and smart card layouts.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _OfficialRcCardTile(),
              SizedBox(height: 12),
              _OfficialDlCardTile(),
            ],
          ),
        ),
        SizedBox(height: 16),
        _GeneratedRcsAdminPanel(),
      ],
    );
  }
}

class _OfficialRcCardTile extends StatelessWidget {
  const _OfficialRcCardTile();

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: Color(0xFFEAECF0)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF8FF),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.credit_card, color: Color(0xFF1E3A8A), size: 24),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: const <Widget>[
                      Text('Indian Union Vehicle Registration Certificate (RC)', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                      SizedBox(height: 2),
                      Text('Official smart card layout (85.6 x 54 mm ratio), Ashoka emblem curve cutout, transport badges, and back-side QR specifications. RC Download: ₹25.', style: TextStyle(color: kMuted, fontSize: 13)),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    Pill(Tone.good('Active')),
                    const SizedBox(height: 4),
                    Pill(Tone.info('RC Download ₹25')),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 16),
            const Divider(height: 1, color: Color(0xFFEAECF0)),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                Row(
                  children: const <Widget>[
                    Icon(Icons.check_circle_outline, color: Color(0xFF047857), size: 18),
                    SizedBox(width: 6),
                    Text('Auto-populated from PeriOne / Vahan record', style: TextStyle(color: Color(0xFF344054), fontSize: 13, fontWeight: FontWeight.w500)),
                  ],
                ),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF1E3A8A),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () => openExternal(context, ApiClient.instance.uri('/api/settings/document-templates/rc/preview.html')),
                  icon: const Icon(Icons.visibility_outlined, size: 18),
                  label: const Text('Preview Official RC Template'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _OfficialDlCardTile extends StatelessWidget {
  const _OfficialDlCardTile();

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: Color(0xFFEAECF0)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF0FDF4),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.badge_outlined, color: Color(0xFF0F766E), size: 24),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: const <Widget>[
                      Text('Indian Union Driving Licence (DL)', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                      SizedBox(height: 2),
                      Text('Official smart card layout, driver photo/signature block, NT/TR validity, back QR code, and vehicle endorsement categories table. DL Download: ₹25.', style: TextStyle(color: kMuted, fontSize: 13)),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    Pill(Tone.good('Active')),
                    const SizedBox(height: 4),
                    Pill(Tone.info('DL Download ₹25')),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 16),
            const Divider(height: 1, color: Color(0xFFEAECF0)),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                Row(
                  children: const <Widget>[
                    Icon(Icons.check_circle_outline, color: Color(0xFF047857), size: 18),
                    SizedBox(width: 6),
                    Text('Auto-populated from Sarathi / DL record', style: TextStyle(color: Color(0xFF344054), fontSize: 13, fontWeight: FontWeight.w500)),
                  ],
                ),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF0F766E),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () => openExternal(context, ApiClient.instance.uri('/api/settings/document-templates/dl/preview.html')),
                  icon: const Icon(Icons.visibility_outlined, size: 18),
                  label: const Text('Preview Official DL Template'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _GeneratedRcsAdminPanel extends StatefulWidget {
  const _GeneratedRcsAdminPanel();

  @override
  State<_GeneratedRcsAdminPanel> createState() => _GeneratedRcsAdminPanelState();
}

class _GeneratedRcsAdminPanelState extends State<_GeneratedRcsAdminPanel> {
  int _reload = 0;

  Future<void> _openRc(String generatedRcId) async {
    try {
      final dynamic data = await ApiClient.instance.post('/api/download-links', <String, dynamic>{
        'kind': 'generated_rc',
        'generated_rc_id': generatedRcId,
      });
      final Uri target = ApiClient.instance.uri('${(data as Map)['path']}');
      if (mounted) await openExternal(context, target);
    } on ApiException catch (error) {
      if (mounted) showMessage(context, error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Panel(
      title: 'Customer Generated RCs',
      subtitle: 'RC records generated from the Get RC quick action (stored as structured RC data and rendered on demand).',
      child: Loader<List<Json>>(
        reloadKey: _reload,
        load: () => ApiClient.instance.items('/api/admin/generated-rcs'),
        builder: (BuildContext context, List<Json> items, Future<void> Function() reload) {
          if (items.isEmpty) {
            return const EmptyState('No customer-generated RCs yet.', icon: Icons.credit_card_outlined);
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () => setState(() => _reload++),
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('Refresh'),
                ),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columns: const <DataColumn>[
                    DataColumn(label: Text('Vehicle No', style: TextStyle(fontWeight: FontWeight.w700))),
                    DataColumn(label: Text('Customer', style: TextStyle(fontWeight: FontWeight.w700))),
                    DataColumn(label: Text('Owner Name', style: TextStyle(fontWeight: FontWeight.w700))),
                    DataColumn(label: Text('Model', style: TextStyle(fontWeight: FontWeight.w700))),
                    DataColumn(label: Text('Status', style: TextStyle(fontWeight: FontWeight.w700))),
                    DataColumn(label: Text('Created', style: TextStyle(fontWeight: FontWeight.w700))),
                    DataColumn(label: Text('Action', style: TextStyle(fontWeight: FontWeight.w700))),
                  ],
                  rows: <DataRow>[
                    for (final Json r in items)
                      DataRow(
                        cells: <DataCell>[
                          DataCell(Text(text(r['vehicle_number']), style: const TextStyle(fontWeight: FontWeight.w700))),
                          DataCell(Text('${text(r['customer_name'])} (${text(r['customer_phone'])})')),
                          DataCell(Text(text(r['owner_name']))),
                          DataCell(Text(text(r['maker_model']))),
                          DataCell(r['paid'] == true ? Pill(Tone.good('Paid')) : Pill(Tone.warn('Unpaid'))),
                          DataCell(Text(formatDate(r['updated_at'] ?? r['created_at']))),
                          DataCell(
                            OutlinedButton.icon(
                              onPressed: () => _openRc('${r['id']}'),
                              icon: const Icon(Icons.visibility_outlined, size: 16),
                              label: const Text('View RC'),
                            ),
                          ),
                        ],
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
}
