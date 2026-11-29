import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/widgets.dart';

/// Admin Transactions Audit page: unified ledger across App payments, Wallet credits/debits, and Public RC/DL orders.
class TransactionsAuditPage extends StatefulWidget {
  const TransactionsAuditPage({super.key});

  @override
  State<TransactionsAuditPage> createState() => _TransactionsAuditPageState();
}

class _TransactionsAuditPageState extends State<TransactionsAuditPage> {
  String _filter = 'all';
  String _status = 'all';
  final TextEditingController _search = TextEditingController();
  int _reload = 0;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Tone _statusTone(String s) => switch (s) {
    'success' => Tone.good('Success'),
    'pending' => Tone.warn('Pending'),
    'failed' => Tone.bad('Failed'),
    _ => Tone.neutral(humanize(s)),
  };

  Tone _sourceTone(String s) => switch (s) {
    'wallet_credit' => Tone.good('Wallet +'),
    'wallet_debit' => Tone.info('Wallet -'),
    'public' => Tone.info('Public'),
    _ => Tone.neutral('App'),
  };

  @override
  Widget build(BuildContext context) {
    return Loader<Json>(
      reloadKey: '$_filter|$_status|$_reload',
      load: () => ApiClient.instance.getMap('/api/admin/transactions-audit', query: <String, String>{'filter': _filter, 'status': _status}),
      builder: (BuildContext context, Json data, Future<void> Function() reload) {
        final Json summary = asMap(data['summary']);
        final String q = _search.text.trim().toLowerCase();
        final List<Json> all = ((data['items'] as List<dynamic>?) ?? const <dynamic>[]).map(asMap).toList();
        final List<Json> items = q.isEmpty
            ? all
            : all.where((Json r) {
                final String hay = '${r['reference']} ${r['customer']} ${r['phone']} ${r['identifier']} ${r['detail']}'.toLowerCase();
                return hay.contains(q);
              }).toList();

        return PageBody(
          children: <Widget>[
            const PageTitle(
              'Transactions Audit',
              subtitle: 'Unified financial audit log across app payments, wallet ledger, and public RC/DL downloads.',
            ),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton.icon(
                onPressed: () => setState(() => _reload++),
                icon: const Icon(Icons.refresh, size: 18),
                label: const Text('Refresh'),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: <Widget>[
                _SummaryBox(label: 'App Collected', value: formatMoney(summary['app_success_total']), color: const Color(0xFF047857)),
                _SummaryBox(label: 'Wallet Credits', value: formatMoney(summary['wallet_credits']), color: const Color(0xFF1E3A8A)),
                _SummaryBox(label: 'Wallet Debits', value: formatMoney(summary['wallet_debits']), color: const Color(0xFFB54708)),
                _SummaryBox(label: 'Public RC/DL Paid', value: formatMoney(summary['public_paid_total']), color: const Color(0xFF0F766E)),
              ],
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                for (final (String, String) f in const <(String, String)>[
                  ('all', 'All Sources'),
                  ('transactions', 'App Payments'),
                  ('wallet', 'Wallet Ledger'),
                  ('public', 'Public RC/DL'),
                ])
                  ChoiceChip(
                    label: Text(f.$2),
                    selected: _filter == f.$1,
                    onSelected: (_) => setState(() => _filter = f.$1),
                  ),
                const SizedBox(width: 12),
                for (final (String, String) s in const <(String, String)>[
                  ('all', 'All Status'),
                  ('success', 'Success'),
                  ('pending', 'Pending'),
                  ('failed', 'Failed'),
                ])
                  ChoiceChip(
                    label: Text(s.$2),
                    selected: _status == s.$1,
                    onSelected: (_) => setState(() => _status = s.$1),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              decoration: inputStyle('Search reference, customer, phone, or vehicle...'),
            ),
            const SizedBox(height: 12),
            Panel(
              title: '${items.length} transaction${items.length == 1 ? '' : 's'}',
              child: items.isEmpty
                  ? const EmptyState('No matching transactions found.', icon: Icons.receipt_long_outlined)
                  : SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        columns: const <DataColumn>[
                          DataColumn(label: Text('Date & Time', style: TextStyle(fontWeight: FontWeight.w700))),
                          DataColumn(label: Text('Source', style: TextStyle(fontWeight: FontWeight.w700))),
                          DataColumn(label: Text('Reference', style: TextStyle(fontWeight: FontWeight.w700))),
                          DataColumn(label: Text('Customer', style: TextStyle(fontWeight: FontWeight.w700))),
                          DataColumn(label: Text('Vehicle / Info', style: TextStyle(fontWeight: FontWeight.w700))),
                          DataColumn(label: Text('Purpose / Detail', style: TextStyle(fontWeight: FontWeight.w700))),
                          DataColumn(label: Text('Method', style: TextStyle(fontWeight: FontWeight.w700))),
                          DataColumn(label: Text('Amount', style: TextStyle(fontWeight: FontWeight.w700))),
                          DataColumn(label: Text('Status', style: TextStyle(fontWeight: FontWeight.w700))),
                        ],
                        rows: <DataRow>[
                          for (final Json r in items)
                            DataRow(
                              cells: <DataCell>[
                                DataCell(Text(formatDateTime(r['created_at']))),
                                DataCell(Pill(_sourceTone('${r['source']}'))),
                                DataCell(Text(text(r['reference']), style: const TextStyle(fontWeight: FontWeight.w700))),
                                DataCell(Text('${text(r['customer'])}${'${r['phone'] ?? ''}'.isNotEmpty ? ' · ${r['phone']}' : ''}')),
                                DataCell(Text(text(r['identifier']))),
                                DataCell(Text(text(r['detail']))),
                                DataCell(Text(text(r['method']))),
                                DataCell(Text(formatMoney(r['amount']), style: const TextStyle(fontWeight: FontWeight.w700))),
                                DataCell(Pill(_statusTone('${r['status']}'))),
                              ],
                            ),
                        ],
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _SummaryBox extends StatelessWidget {
  const _SummaryBox({required this.label, required this.value, required this.color});
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 190,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFEAECF0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(label, style: const TextStyle(color: kMuted, fontSize: 12, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(value, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: color)),
        ],
      ),
    );
  }
}
