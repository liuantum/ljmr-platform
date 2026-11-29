import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/session.dart';
import '../core/widgets.dart';

/// Colorful, premium dashboard for admin (whole business) and staff (their assigned vehicles).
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
            Container(
              padding: const EdgeInsets.all(22),
              margin: const EdgeInsets.only(bottom: 18),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: admin
                      ? const <Color>[Color(0xFF1E3A8A), Color(0xFF2563EB), Color(0xFF7C3AED)]
                      : const <Color>[Color(0xFF0F766E), Color(0xFF059669), Color(0xFF0284C7)],
                ),
                boxShadow: const <BoxShadow>[
                  BoxShadow(color: Color(0x261E3A8A), blurRadius: 18, offset: Offset(0, 8)),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 12,
                    runSpacing: 10,
                    children: <Widget>[
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              admin ? 'ADMIN COMMAND CENTER' : 'STAFF WORKSPACE',
                              style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Welcome back, ${account.firstName}',
                            style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            admin
                                ? 'Monitor vehicles, renewals, C-book checks, wallet & public RC/DL revenue at a glance.'
                                : 'Stay on top of your assigned vehicles, renewals, and customer follow-ups.',
                            style: TextStyle(color: Colors.white.withValues(alpha: 0.88), fontSize: 13.5),
                          ),
                        ],
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: <Widget>[
                          _HeroChip(icon: Icons.directions_car_rounded, label: 'Vehicles', onTap: () => onNavigate('Vehicles')),
                          _HeroChip(icon: Icons.photo_library_rounded, label: 'Uploads verify', onTap: () => onNavigate('Uploads verify')),
                          if (admin) _HeroChip(icon: Icons.receipt_long_rounded, label: 'Payments', onTap: () => onNavigate('Payments')),
                          if (admin) _HeroChip(icon: Icons.swap_horiz_rounded, label: 'Transactions', onTap: () => onNavigate('Transactions')),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: <Widget>[
                _KpiTile(
                  label: admin ? 'Total Vehicles' : 'My Vehicles',
                  value: text(s['vehicles']),
                  icon: Icons.directions_car_rounded,
                  accent: const Color(0xFF2563EB),
                  onTap: () => onNavigate('Vehicles'),
                ),
                _KpiTile(
                  label: 'Due in 30 Days',
                  value: text(s['expiring_soon']),
                  icon: Icons.event_rounded,
                  accent: const Color(0xFFD97706),
                  onTap: () => onNavigate('Reminders'),
                ),
                _KpiTile(
                  label: 'Expired Docs',
                  value: text(s['expired_documents']),
                  icon: Icons.warning_amber_rounded,
                  accent: const Color(0xFFDC2626),
                  onTap: () => onNavigate('Reminders'),
                ),
                _KpiTile(
                  label: 'New Customers (30d)',
                  value: text(s['new_customers_month']),
                  icon: Icons.person_add_alt_1_rounded,
                  accent: const Color(0xFF059669),
                  onTap: () => onNavigate('Customers'),
                ),
                if (admin)
                  _KpiTile(
                    label: 'Payments to Review',
                    value: text(s['pending_payments']),
                    icon: Icons.hourglass_top_rounded,
                    accent: const Color(0xFFEA580C),
                    onTap: () => onNavigate('Payments'),
                  ),
                if (admin)
                  _KpiTile(
                    label: 'Revenue This Month',
                    value: formatMoney(s['month_revenue']),
                    icon: Icons.payments_rounded,
                    accent: const Color(0xFF7C3AED),
                    onTap: () => onNavigate('Transactions'),
                  ),
                if (admin)
                  _KpiTile(
                    label: 'Active Staff',
                    value: text(s['active_staff']),
                    icon: Icons.groups_rounded,
                    accent: const Color(0xFF0D9488),
                    onTap: () => onNavigate('Team'),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            LayoutBuilder(
              builder: (BuildContext context, BoxConstraints c) {
                final Widget chart = Panel(
                  title: 'Vehicles Added (Last 12 Months)',
                  subtitle: 'Monthly onboarding trend',
                  child: _BarChart(items: activity),
                );
                final Widget urgent = Panel(
                  title: 'Due This Week or Overdue',
                  subtitle: 'Priority renewals needing attention',
                  actions: <Widget>[
                    FilledButton.tonal(onPressed: () => onNavigate('Reminders'), child: const Text('See all')),
                  ],
                  child: due.isEmpty
                      ? const EmptyState('Nothing urgent right now.', icon: Icons.event_available_outlined)
                      : Column(
                          children: due.map((Json r) {
                            final int days = int.tryParse('${r['days_left']}') ?? 0;
                            return Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: const Color(0xFFE2E8F0)),
                              ),
                              child: Row(
                                children: <Widget>[
                                  Container(
                                    width: 34,
                                    height: 34,
                                    decoration: BoxDecoration(
                                      color: (days < 0 ? const Color(0xFFDC2626) : const Color(0xFFD97706)).withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Icon(
                                      days < 0 ? Icons.error_outline_rounded : Icons.schedule_rounded,
                                      size: 18,
                                      color: days < 0 ? const Color(0xFFDC2626) : const Color(0xFFD97706),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: <Widget>[
                                        Text('${text(r['vehicle_number'])} · ${text(r['document_key'])}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                                        Text('${text(r['owner_name'])} · ${formatDate(r['expires_on'])}', style: const TextStyle(color: kMuted, fontSize: 12)),
                                      ],
                                    ),
                                  ),
                                  Pill(days < 0 ? Tone.bad('Expired') : Tone.warn(days == 0 ? 'Today' : '$days days')),
                                ],
                              ),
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

class _HeroChip extends StatelessWidget {
  const _HeroChip({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.16),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 16, color: Colors.white),
              const SizedBox(width: 6),
              Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12.5)),
            ],
          ),
        ),
      ),
    );
  }
}

class _KpiTile extends StatelessWidget {
  const _KpiTile({required this.label, required this.value, required this.icon, required this.accent, this.onTap});
  final String label;
  final String value;
  final IconData icon;
  final Color accent;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          width: 215,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: accent.withValues(alpha: 0.22)),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: <Color>[Colors.white, accent.withValues(alpha: 0.05)],
            ),
            boxShadow: const <BoxShadow>[
              BoxShadow(color: Color(0x08101828), blurRadius: 10, offset: Offset(0, 3)),
            ],
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: accent, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(value, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: const Color(0xFF0F172A))),
                    const SizedBox(height: 2),
                    Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: kMuted)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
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
                    Text('${counts[i]}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: kMuted)),
                    const SizedBox(height: 4),
                    Flexible(
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        height: top == 0 ? 4 : (140 * (counts[i] / top)).clamp(4, 140).toDouble(),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(6),
                          gradient: const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: <Color>[Color(0xFF3B82F6), Color(0xFF7C3AED)],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      text(items[i]['label']).split(' ').first,
                      style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: kMuted),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
