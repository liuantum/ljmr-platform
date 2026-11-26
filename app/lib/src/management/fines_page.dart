import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/session.dart';
import '../core/widgets.dart';
import '../customer/customer_shell.dart' show ChallanList;

/// e-Challan fines: look up a vehicle on PeriOne and list stored results.
class ManagementFinesPage extends StatefulWidget {
  const ManagementFinesPage({super.key, required this.account, this.initialVehicle = ''});
  final Account account;
  final String initialVehicle;

  @override
  State<ManagementFinesPage> createState() => _ManagementFinesPageState();
}

class _ManagementFinesPageState extends State<ManagementFinesPage> {
  late final TextEditingController _number = TextEditingController(text: widget.initialVehicle);
  int _reload = 0;
  bool _busy = false;

  @override
  void dispose() {
    _number.dispose();
    super.dispose();
  }

  Future<void> _lookup() async {
    setState(() => _busy = true);
    final bool ok = await runAction(context, () async {
      final dynamic data = await ApiClient.instance.post('/api/integrations/perione/challans', <String, dynamic>{
        'vehicle_number': _number.text.trim().toUpperCase(),
      });
      final int count = asMaps(asMap(data)['items']).length;
      if (mounted) showMessage(context, count == 0 ? 'No fines found for this vehicle.' : '$count fine${count == 1 ? '' : 's'} found and saved.');
    });
    if (mounted) {
      setState(() {
        _busy = false;
        if (ok) _reload++;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Loader<List<Json>>(
      reloadKey: _reload,
      load: () => ApiClient.instance.items('/api/challans'),
      builder: (BuildContext context, List<Json> items, Future<void> Function() reload) {
        final String filter = widget.initialVehicle.toUpperCase();
        final List<Json> shown = filter.isEmpty ? items : items.where((Json c) => '${c['vehicle_number']}'.toUpperCase() == filter).toList();
        return PageBody(
          children: <Widget>[
            if (widget.initialVehicle.isEmpty)
              const PageTitle('Traffic fines', subtitle: 'Look up e-Challan fines from PeriOne Vahan. Results are saved and shown to the customer.'),
            Panel(
              title: 'Look up a vehicle',
              child: Wrap(
                spacing: 12,
                runSpacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  SizedBox(
                    width: 280,
                    child: TextField(
                      controller: _number,
                      textCapitalization: TextCapitalization.characters,
                      decoration: inputStyle('Registration number'),
                      onSubmitted: (_) => _lookup(),
                    ),
                  ),
                  FilledButton.icon(onPressed: _busy ? null : _lookup, icon: const Icon(Icons.search), label: Text(_busy ? 'Checking...' : 'Check fines')),
                ],
              ),
            ),
            Panel(
              title: filter.isEmpty ? 'Fines on record' : 'Fines for $filter',
              child: shown.isEmpty ? const EmptyState('No fines on record.', icon: Icons.verified_outlined) : ChallanList(items: shown, showCustomer: true),
            ),
          ],
        );
      },
    );
  }
}
