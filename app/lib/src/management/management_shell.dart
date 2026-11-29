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

/// Web portal for administrators and staff: colorful dark-indigo sidebar + section body.
class ManagementShell extends StatefulWidget {
  const ManagementShell({super.key, required this.account});
  final Account account;

  @override
  State<ManagementShell> createState() => _ManagementShellState();
}

class _Section {
  const _Section(this.label, this.icon, this.accent, this.build, {this.group});
  final String label;
  final IconData icon;
  final Color accent;
  final Widget Function() build;
  final String? group;
}

class _ManagementShellState extends State<ManagementShell> {
  int _index = 0;
  int _visit = 0;

  late final List<_Section> _sections = widget.account.isAdmin ? _adminSections() : _staffSections();

  void _go(String label) {
    final int i = _sections.indexWhere((_Section s) => s.label == label);
    if (i != -1) {
      setState(() {
        _index = i;
        _visit++;
      });
    }
  }

  List<_Section> _adminSections() {
    final Account a = widget.account;
    return <_Section>[
      _Section('Dashboard', Icons.space_dashboard_rounded, const Color(0xFF38BDF8), () => DashboardPage(account: a, onNavigate: _go), group: 'Overview'),
      _Section('Vehicles', Icons.directions_car_rounded, const Color(0xFF60A5FA), () => ManagementVehiclesPage(account: a), group: 'Operations'),
      _Section('Reminders', Icons.event_note_rounded, const Color(0xFFFBBF24), () => const RemindersPage()),
      _Section('Renewal requests', Icons.autorenew_rounded, const Color(0xFF34D399), () => RenewalRequestsPage(account: a)),
      _Section('Uploads verify', Icons.photo_library_rounded, const Color(0xFFA78BFA), () => PhotoChecksPage(account: a)),
      _Section('Customers', Icons.people_rounded, const Color(0xFF2DD4BF), () => CustomersPage(account: a)),
      _Section('Payments', Icons.receipt_long_rounded, const Color(0xFF4ADE80), () => const PaymentsAdminPage(), group: 'Finance & Audit'),
      _Section('Transactions', Icons.swap_horiz_rounded, const Color(0xFF38BDF8), () => const TransactionsAuditPage()),
      _Section('Fines', Icons.gavel_rounded, const Color(0xFFFB7185), () => ManagementFinesPage(account: a)),
      _Section('Reports', Icons.assessment_rounded, const Color(0xFFC084FC), () => ReportsPage(account: a)),
      _Section('Audit logs', Icons.history_rounded, const Color(0xFF94A3B8), () => const ActivityLogsPage()),
      _Section('Messaging', Icons.forum_rounded, const Color(0xFF34D399), () => MessagingPage(account: a), group: 'Engagement'),
      _Section('Ads', Icons.campaign_rounded, const Color(0xFFF472B6), () => const PromotionsPage()),
      _Section('Contact inbox', Icons.mail_rounded, const Color(0xFF60A5FA), () => const InboxPage()),
      _Section('Reviews', Icons.star_rounded, const Color(0xFFFBBF24), () => const ReviewsAdminPage()),
      _Section('Team', Icons.badge_rounded, const Color(0xFF2DD4BF), () => TeamPage(account: a), group: 'Administration'),
      _Section('Settings', Icons.settings_rounded, const Color(0xFFA78BFA), () => const SettingsPage()),
      _Section('My profile', Icons.person_rounded, const Color(0xFF94A3B8), () => const ProfilePage()),
    ];
  }

  List<_Section> _staffSections() {
    final Account a = widget.account;
    return <_Section>[
      _Section('Dashboard', Icons.space_dashboard_rounded, const Color(0xFF38BDF8), () => DashboardPage(account: a, onNavigate: _go), group: 'Overview'),
      _Section('Vehicles', Icons.directions_car_rounded, const Color(0xFF60A5FA), () => ManagementVehiclesPage(account: a), group: 'Operations'),
      _Section('Reminders', Icons.event_note_rounded, const Color(0xFFFBBF24), () => const RemindersPage()),
      _Section('Renewal requests', Icons.autorenew_rounded, const Color(0xFF34D399), () => RenewalRequestsPage(account: a)),
      _Section('Uploads verify', Icons.photo_library_rounded, const Color(0xFFA78BFA), () => PhotoChecksPage(account: a)),
      _Section('Customers', Icons.people_rounded, const Color(0xFF2DD4BF), () => CustomersPage(account: a)),
      _Section('Fines', Icons.gavel_rounded, const Color(0xFFFB7185), () => ManagementFinesPage(account: a), group: 'Work & Reports'),
      _Section('Messaging', Icons.forum_rounded, const Color(0xFF34D399), () => MessagingPage(account: a)),
      _Section('Reports', Icons.assessment_rounded, const Color(0xFFC084FC), () => ReportsPage(account: a)),
      _Section('My performance', Icons.insights_rounded, const Color(0xFFFBBF24), () => const PerformancePage(), group: 'Account'),
      _Section('My profile', Icons.person_rounded, const Color(0xFF94A3B8), () => const ProfilePage()),
    ];
  }

  Widget _menu({required bool drawer}) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[Color(0xFF0F172A), Color(0xFF1E293B)],
        ),
      ),
      child: ListView(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
        children: <Widget>[
          Container(
            padding: const EdgeInsets.all(12),
            margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8)),
                  child: const BrandLogo(height: 32, alignment: Alignment.centerLeft),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: widget.account.isAdmin
                          ? const <Color>[Color(0xFF2563EB), Color(0xFF7C3AED)]
                          : const <Color>[Color(0xFF0F766E), Color(0xFF059669)],
                    ),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    widget.account.isAdmin ? 'ADMIN PORTAL' : 'STAFF PORTAL',
                    style: const TextStyle(fontSize: 10.5, letterSpacing: 1.1, fontWeight: FontWeight.w800, color: Colors.white),
                  ),
                ),
              ],
            ),
          ),
          for (int i = 0; i < _sections.length; i++) ...<Widget>[
            if (_sections[i].group != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 10, 10, 4),
                child: Text(
                  _sections[i].group!.toUpperCase(),
                  style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 1.1, color: Color(0xFF64748B)),
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 1.5),
              child: Material(
                color: i == _index ? _sections[i].accent.withValues(alpha: 0.16) : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () {
                    setState(() {
                      _index = i;
                      _visit++;
                    });
                    if (drawer) Navigator.of(context).pop();
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                    child: Row(
                      children: <Widget>[
                        Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: i == _index ? _sections[i].accent : _sections[i].accent.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Icon(
                            _sections[i].icon,
                            size: 16,
                            color: i == _index ? const Color(0xFF0F172A) : _sections[i].accent,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _sections[i].label,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: i == _index ? FontWeight.w700 : FontWeight.w500,
                              color: i == _index ? Colors.white : const Color(0xFFCBD5E1),
                            ),
                          ),
                        ),
                        if (i == _index)
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(color: _sections[i].accent, shape: BoxShape.circle),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool wide = MediaQuery.sizeOf(context).width >= 1000;
    final _Section current = _sections[_index];
    final String initials = widget.account.fullName.trim().isEmpty
        ? 'A'
        : widget.account.fullName.trim().split(RegExp(r'\s+')).take(2).map((String p) => p[0].toUpperCase()).join();
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FB),
      appBar: AppBar(
        elevation: 0,
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: const Color(0xFFE6EAF2)),
        ),
        title: Row(
          children: <Widget>[
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: current.accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(current.icon, size: 18, color: const Color(0xFF0F172A)),
            ),
            const SizedBox(width: 10),
            Text(current.label, style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF0F172A))),
          ],
        ),
        actions: <Widget>[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              children: <Widget>[
                CircleAvatar(
                  radius: 12,
                  backgroundColor: widget.account.isAdmin ? const Color(0xFF2563EB) : const Color(0xFF0F766E),
                  child: Text(initials, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Colors.white)),
                ),
                const SizedBox(width: 8),
                Text(widget.account.fullName, style: const TextStyle(color: Color(0xFF0F172A), fontWeight: FontWeight.w600, fontSize: 13)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: kBrand),
            onPressed: () => AppSession.instance.logout(),
            icon: const Icon(Icons.logout_rounded, size: 18),
            label: const Text('Sign out'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      drawer: wide ? null : Drawer(child: _menu(drawer: true)),
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (wide) SizedBox(width: 256, child: _menu(drawer: false)),
          Expanded(
            child: KeyedSubtree(key: ValueKey<String>('${current.label}#$_visit'), child: current.build()),
          ),
        ],
      ),
    );
  }
}
