import 'package:material_ui/material_ui.dart';

import '../admin/admin_pages.dart';
import '../admin/settings_page.dart';
import '../admin/transactions_audit_page.dart';
import '../core/brand.dart';
import '../core/session.dart';
import '../core/widgets.dart';
import '../customer/profile_page.dart';
import 'customer_records.dart';
import 'dashboard_page.dart';
import 'fines_page.dart';
import 'messaging.dart';
import 'people_pages.dart';
import 'renewals_page.dart';
import 'reports_page.dart';
import 'vehicles_page.dart';

class _Section {
  const _Section(this.label, this.icon, this.build);
  final String label;
  final IconData icon;
  final Widget Function() build;
}

/// Web portal for admin and staff. The sections shown depend on the role.
class ManagementShell extends StatefulWidget {
  const ManagementShell({super.key, required this.account});
  final Account account;

  @override
  State<ManagementShell> createState() => _ManagementShellState();
}

class _ManagementShellState extends State<ManagementShell> {
  int _index = 0;
  // Bumped when a section is opened so it reloads fresh data.
  int _visit = 0;

  late final List<_Section> _sections = widget.account.isAdmin ? _adminSections() : _staffSections();

  void _go(String label) {
    final int i = _sections.indexWhere((_Section s) => s.label == label);
    if (i >= 0) {
      setState(() {
        _index = i;
        _visit++;
      });
    }
  }

  List<_Section> _adminSections() {
    final Account a = widget.account;
    return <_Section>[
      _Section('Dashboard', Icons.space_dashboard_outlined, () => DashboardPage(account: a, onNavigate: _go)),
      _Section('Vehicles', Icons.directions_car_outlined, () => ManagementVehiclesPage(account: a)),
      _Section('Reminders', Icons.event_note_outlined, () => const RemindersPage()),
      _Section('Renewal requests', Icons.autorenew, () => RenewalRequestsPage(account: a)),
      _Section('Uploads verify', Icons.photo_library_outlined, () => PhotoChecksPage(account: a)),
      _Section('Customers', Icons.people_outline, () => CustomersPage(account: a)),
      _Section('Payments', Icons.receipt_long_outlined, () => const PaymentsAdminPage()),
      _Section('Transactions', Icons.swap_horiz_outlined, () => const TransactionsAuditPage()),
      _Section('Fines', Icons.gavel_outlined, () => ManagementFinesPage(account: a)),
      _Section('Messaging', Icons.forum_outlined, () => MessagingPage(account: a)),
      _Section('Ads', Icons.campaign_outlined, () => const PromotionsPage()),
      _Section('Contact inbox', Icons.mail_outline, () => const InboxPage()),
      _Section('Reviews', Icons.star_outline, () => const ReviewsAdminPage()),
      _Section('Reports', Icons.assessment_outlined, () => ReportsPage(account: a)),
      _Section('Audit logs', Icons.history, () => const ActivityLogsPage()),
      _Section('Team', Icons.badge_outlined, () => TeamPage(account: a)),
      _Section('Settings', Icons.settings_outlined, () => const SettingsPage()),
      _Section('My profile', Icons.person_outline, () => const ProfilePage()),
    ];
  }

  List<_Section> _staffSections() {
    final Account a = widget.account;
    return <_Section>[
      _Section('Dashboard', Icons.space_dashboard_outlined, () => DashboardPage(account: a, onNavigate: _go)),
      _Section('Vehicles', Icons.directions_car_outlined, () => ManagementVehiclesPage(account: a)),
      _Section('Reminders', Icons.event_note_outlined, () => const RemindersPage()),
      _Section('Renewal requests', Icons.autorenew, () => RenewalRequestsPage(account: a)),
      _Section('Uploads verify', Icons.photo_library_outlined, () => PhotoChecksPage(account: a)),
      _Section('Customers', Icons.people_outline, () => CustomersPage(account: a)),
      _Section('Fines', Icons.gavel_outlined, () => ManagementFinesPage(account: a)),
      _Section('Messaging', Icons.forum_outlined, () => MessagingPage(account: a)),
      _Section('Reports', Icons.assessment_outlined, () => ReportsPage(account: a)),
      _Section('My performance', Icons.insights_outlined, () => const PerformancePage()),
      _Section('My profile', Icons.person_outline, () => const ProfilePage()),
    ];
  }

  Widget _menu({required bool drawer}) {
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 12),
      children: <Widget>[
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: BrandLogo(height: 40, alignment: Alignment.centerLeft),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: Text(
            '${widget.account.isAdmin ? 'ADMIN' : 'STAFF'} PORTAL',
            style: const TextStyle(fontSize: 11, letterSpacing: 1.2, fontWeight: FontWeight.w700, color: kMuted),
          ),
        ),
        for (int i = 0; i < _sections.length; i++)
          ListTile(
            dense: true,
            selected: i == _index,
            selectedTileColor: kBrand.withValues(alpha: 0.08),
            leading: Icon(_sections[i].icon, size: 20),
            title: Text(_sections[i].label),
            onTap: () {
              setState(() {
                _index = i;
                _visit++;
              });
              if (drawer) Navigator.of(context).pop();
            },
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool wide = MediaQuery.sizeOf(context).width >= 1000;
    final _Section current = _sections[_index];
    return Scaffold(
      appBar: AppBar(
        title: Text(current.label),
        actions: <Widget>[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Center(
              child: Text(widget.account.fullName, style: const TextStyle(color: kMuted)),
            ),
          ),
          TextButton.icon(onPressed: () => AppSession.instance.logout(), icon: const Icon(Icons.logout, size: 18), label: const Text('Sign out')),
          const SizedBox(width: 8),
        ],
      ),
      drawer: wide ? null : Drawer(child: _menu(drawer: true)),
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (wide)
            SizedBox(
              width: 248,
              child: Material(color: Colors.white, child: _menu(drawer: false)),
            ),
          if (wide) const VerticalDivider(width: 1),
          Expanded(
            child: KeyedSubtree(key: ValueKey<String>('${current.label}#$_visit'), child: current.build()),
          ),
        ],
      ),
    );
  }
}
