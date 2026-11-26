import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/session.dart';
import '../core/widgets.dart';

/// Dashboard for admin (whole business) and staff (their assigned vehicles).
class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key, required this.account, required this.onNavigate});
  final Account account;

  /// Opens another section by its label, for example 'Vehicles' or 'Payments'.
  final void Function(String section) onNavigate;

  @override
  Widget build(BuildContext context) {
    return Loader<(Json, List<Json>, List<Json>)>(
      load: () async => (
        await ApiClient.instance.getMap('/api/dashboard/summary'),
        await ApiClient.instance.items('/api/dashboard/activity'),
        await ApiClient.instance.items('/api/reminders'),
      ),
      builder: (BuildContext context, (Json, List<Json>, List<Json>) data, Future<void> Function() reload) {
        final Json s = data.$1;
        final List<Json> activity = data.$2;
        final List<Json> due = data.$3.where((Json r) => (int.tryParse('${r['days_left']}') ?? 99) <= 7).take(8).toList();
        final bool admin = account.isAdmin;
        return PageBody(
          children: <Widget>[
            PageTitle('Welcome back, ${account.firstName}', subtitle: admin ? 'Business overview' : 'Your assigned vehicles'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                StatCard(
                  label: admin ? 'Vehicles' : 'My vehicles',
                  value: text(s['vehicles']),
                  icon: Icons.directions_car_outlined,
                  onTap: () => onNavigate('Vehicles'),
                ),
                StatCard(
                  label: 'Due in 30 days',
                  value: text(s['expiring_soon']),
                  icon: Icons.event_outlined,
                  color: const Color(0xFFB54708),
                  onTap: () => onNavigate('Reminders'),
                ),
                StatCard(
                  label: 'Expired documents',
                  value: text(s['expired_documents']),
                  icon: Icons.error_outline,
                  color: const Color(0xFFB42318),
                  onTap: () => onNavigate('Reminders'),
                ),
                StatCard(
                  label: 'New customers this month',
                  value: text(s['new_customers_month']),
                  icon: Icons.person_add_alt,
                  color: kAccent,
                  onTap: () => onNavigate('Customers'),
                ),
                if (admin)
                  StatCard(
                    label: 'Payments to review',
                    value: text(s['pending_payments']),
                    icon: Icons.hourglass_empty,
                    color: const Color(0xFFB54708),
                    onTap: () => onNavigate('Payments'),
                  ),
                if (admin) StatCard(label: 'Revenue this month', value: formatMoney(s['month_revenue']), icon: Icons.payments_outlined, color: kAccent),
                if (admin) StatCard(label: 'Active staff', value: text(s['active_staff']), icon: Icons.groups_outlined, onTap: () => onNavigate('Team')),
              ],
            ),
            const SizedBox(height: 16),
            LayoutBuilder(
              builder: (BuildContext context, BoxConstraints c) {
                final Widget chart = Panel(
                  title: 'Vehicles added, last 12 months',
                  child: _BarChart(items: activity),
                );
                final Widget urgent = Panel(
                  title: 'Due this week or overdue',
                  actions: <Widget>[TextButton(onPressed: () => onNavigate('Reminders'), child: const Text('See all'))],
                  child: due.isEmpty
                      ? const EmptyState('Nothing urgent.', icon: Icons.event_available_outlined)
                      : Column(
                          children: due.map((Json r) {
                            final int days = int.tryParse('${r['days_left']}') ?? 0;
                            return ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text('${text(r['vehicle_number'])} · ${text(r['document_key'])}'),
                              subtitle: Text('${text(r['owner_name'])} · ${formatDate(r['expires_on'])}'),
                              trailing: Pill(days < 0 ? Tone.bad('Expired') : Tone.warn(days == 0 ? 'Today' : '$days days')),
                            );
                          }).toList(),
                        ),
                );
                if (c.maxWidth < 860) return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: <Widget>[chart, urgent]);
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(child: chart),
                    const SizedBox(width: 16),
                    Expanded(child: urgent),
                  ],
                );
              },
            ),
          ],
        );
      },
    );
  }
}

class _BarChart extends StatelessWidget {
  const _BarChart({required this.items});
  final List<Json> items;

  @override
  Widget build(BuildContext context) {
    final List<int> counts = items.map((Json i) => int.tryParse('${i['count']}') ?? 0).toList();
    final int top = counts.fold<int>(0, (int a, int b) => a > b ? a : b);
    if (items.isEmpty) return const EmptyState('No data yet.');
    return SizedBox(
      height: 200,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          for (int i = 0; i < items.length; i++)
            Expanded(
              child: Tooltip(
                message: '${text(items[i]['label'])}: ${counts[i]}',
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: <Widget>[
                    Text('${counts[i]}', style: const TextStyle(fontSize: 11, color: kMuted)),
                    const SizedBox(height: 4),
                    Container(
                      height: top == 0 ? 2 : 2 + 140 * counts[i] / top,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(color: kBrand, borderRadius: BorderRadius.circular(4)),
                    ),
                    const SizedBox(height: 6),
                    Text(text(items[i]['label']), style: const TextStyle(fontSize: 11, color: kMuted)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
