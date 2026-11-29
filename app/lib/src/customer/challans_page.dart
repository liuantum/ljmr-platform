import 'package:material_ui/material_ui.dart' hide Text;

import '../core/api.dart';
import '../core/downloads.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/widgets.dart';
import 'ui.dart';

/// Official government e-Challan site. Fines are paid there directly; JMR never collects fine money.
final Uri kEchallanSite = Uri.parse('https://echallan.parivahan.gov.in/');

Future<void> payChallanOfficially(BuildContext context, Json challan) async {
  final bool go = await confirm(
    context,
    'Pay on the e-Challan site',
    'Fines are paid directly to the traffic department on the official e-Challan website (echallan.parivahan.gov.in). '
        'Search for challan ${text(challan['challan_number'])} or your vehicle number there.\n\n'
        'After you pay, come back and tap "Check" to refresh the status here.',
    action: 'Open e-Challan site',
  );
  if (go && context.mounted) await openExternal(context, kEchallanSite);
}

/// e-Challan tracker: pick one of your vehicles, check PeriOne for fines, then pay on the official site.
class ChallansPage extends StatefulWidget {
  const ChallansPage({super.key, required this.reloadKey, required this.onChanged});
  final Object reloadKey;
  final VoidCallback onChanged;

  @override
  State<ChallansPage> createState() => _ChallansPageState();
}

class _ChallansPageState extends State<ChallansPage> {
  String? _vehicle;
  bool _busy = false;
  int _reload = 0;

  Future<void> _check() async {
    final String? number = _vehicle;
    if (number == null) return;
    setState(() => _busy = true);
    final bool ok = await runAction(context, () async {
      final Json r = asMap(await ApiClient.instance.post('/api/customer/challans/check', <String, dynamic>{'vehicle_number': number}));
      final int found = asMaps(r['items']).length;
      if (mounted) showMessage(context, found == 0 ? 'No fines found for $number.' : '$found fine${found == 1 ? '' : 's'} found for $number.');
    });
    if (mounted) {
      setState(() {
        _busy = false;
        if (ok) _reload++;
      });
    }
    if (ok) widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    return Loader<(List<Json>, List<Json>)>(
      reloadKey: '${widget.reloadKey}-$_reload',
      load: () async => (await loadMyVehicles(), await ApiClient.instance.items('/api/challans')),
      builder: (BuildContext context, (List<Json>, List<Json>) data, Future<void> Function() reload) {
        final List<Json> vehicles = data.$1;
        final List<Json> challans = data.$2;
        _vehicle ??= vehicles.isEmpty ? null : '${vehicles.first['vehicle_number']}';
        final List<Json> open = challans.where((Json c) => c['status'] == 'open').toList();
        final List<Json> closed = challans.where((Json c) => c['status'] != 'open').toList();
        final double due = open.fold<double>(0, (double sum, Json c) => sum + (double.tryParse('${c['amount']}') ?? 0));
        return PageBody(
          maxWidth: 760,
          children: <Widget>[
            SoftCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  const Text('Vehicle number', style: TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  if (vehicles.isEmpty)
                    const Text('Add a vehicle first. You can check fines for vehicles in your account.', style: TextStyle(color: kMuted))
                  else
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Select<String>(
                            label: 'Vehicle',
                            value: _vehicle,
                            items: vehicles.map((Json v) => ('${v['vehicle_number']}', text(v['vehicle_number']))).toList(),
                            onChanged: (String? v) => setState(() => _vehicle = v),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(onPressed: _busy ? null : _check, child: Text(_busy ? 'Checking...' : 'Check')),
                      ],
                    ),
                ],
              ),
            ),
            SectionTitle('Pending challans (${open.length})'),
            if (open.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  'Total due ${formatMoney(due)}',
                  style: const TextStyle(color: Color(0xFFB42318), fontWeight: FontWeight.w700),
                ),
              ),
            if (open.isEmpty)
              const EmptyState('No pending fines. Tap "Check" to look up the latest.', icon: Icons.verified_outlined)
            else
              for (final Json c in open) _ChallanCard(challan: c),
            if (closed.isNotEmpty) ...<Widget>[SectionTitle('Paid and closed (${closed.length})'), for (final Json c in closed) _ChallanCard(challan: c)],
          ],
        );
      },
    );
  }
}

class _ChallanCard extends StatelessWidget {
  const _ChallanCard({required this.challan});
  final Json challan;

  @override
  Widget build(BuildContext context) {
    final Json c = challan;
    final bool open = c['status'] == 'open';
    return SoftCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Icon(open ? Icons.error_outline : Icons.check_circle_outline, color: open ? const Color(0xFFB42318) : const Color(0xFF067647), size: 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('Challan no. ${text(c['challan_number'])}', style: const TextStyle(fontWeight: FontWeight.w700)),
                Text('${text(c['vehicle_number'])} · ${text(c['offence'])}', style: const TextStyle(color: kMuted)),
                const SizedBox(height: 4),
                Text(formatMoney(c['amount']), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                Text(
                  <String>[formatDate(c['issued_on']), if (parseDate(c['due_on']) != null) 'due ${formatDate(c['due_on'])}'].join(' · '),
                  style: const TextStyle(color: kMuted, fontSize: 12),
                ),
              ],
            ),
          ),
          if (open)
            FilledButton(
              style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10)),
              onPressed: () => payChallanOfficially(context, c),
              child: const Text('Pay now'),
            )
          else
            Pill(statusTone(c['status'])),
        ],
      ),
    );
  }
}

/// Plain list of fines, used by the staff and admin portals.
class ChallanList extends StatelessWidget {
  const ChallanList({super.key, required this.items, this.showCustomer = false});
  final List<Json> items;
  final bool showCustomer;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: items
          .map(
            (Json c) => ListTile(
              contentPadding: EdgeInsets.zero,
              isThreeLine: true,
              title: Text('${text(c['vehicle_number'])} · ${formatMoney(c['amount'])}'),
              subtitle: Text(
                <String>[
                  text(c['offence']),
                  'Challan ${text(c['challan_number'])} · issued ${formatDate(c['issued_on'])}${parseDate(c['due_on']) != null ? ' · due ${formatDate(c['due_on'])}' : ''}',
                  if (showCustomer) 'Customer: ${text(c['customer_name'])}',
                ].join('\n'),
              ),
              trailing: Pill(statusTone(c['status'])),
            ),
          )
          .toList(),
    );
  }
}
