import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/downloads.dart';
import '../core/format.dart';
import '../core/session.dart';
import '../core/widgets.dart';
import 'customer_records.dart';
import 'messaging.dart';
import 'vehicles_page.dart' show ManagementVehicleDetail;

/// Admin sets a temporary password for someone who cannot reset it themselves. Signs them out everywhere.
Future<void> setTemporaryPassword(BuildContext context, Json person) async {
  // Customers need 8+ characters; staff and admins 12+ (the server checks too).
  final int min = '${person['role'] ?? 'customer'}' == 'customer' ? 8 : 12;
  final String? password = await promptText(
    context,
    'Temporary password for ${text(person['full_name'])}',
    label: 'At least $min characters. Share it with them securely.',
  );
  if (password == null || !context.mounted) return;
  if (password.length < min) {
    showMessage(context, 'Use at least $min characters.');
    return;
  }
  await runAction(
    context,
    () => ApiClient.instance.patch('/api/accounts/${person['id']}/password', <String, dynamic>{'password': password}),
    success: 'Password changed. They have been signed out on all devices.',
  );
}

/// Customer accounts. Admin can block and reactivate; staff see customers of their vehicles.
class CustomersPage extends StatefulWidget {
  const CustomersPage({super.key, required this.account});
  final Account account;

  @override
  State<CustomersPage> createState() => _CustomersPageState();
}

class _CustomersPageState extends State<CustomersPage> {
  final TextEditingController _search = TextEditingController();
  int _reload = 0;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _setStatus(Json c, String status) async {
    if (status != 'active' &&
        !await confirm(
          context,
          'Block ${text(c['full_name'])}?',
          'They will be signed out and cannot sign in until reactivated.',
          action: 'Block',
          destructive: true,
        )) {
      return;
    }
    if (!mounted) return;
    final bool ok = await runAction(
      context,
      () => ApiClient.instance.patch('/api/accounts/${c['id']}/status', <String, dynamic>{'status': status}),
      success: status == 'active' ? 'Account reactivated.' : 'Account blocked.',
    );
    if (ok) setState(() => _reload++);
  }

  @override
  Widget build(BuildContext context) {
    return Loader<List<Json>>(
      reloadKey: '$_reload|${_search.text}',
      load: () => ApiClient.instance.items('/api/customers', query: <String, String>{if (_search.text.trim().isNotEmpty) 'search': _search.text.trim()}),
      builder: (BuildContext context, List<Json> items, Future<void> Function() reload) => PageBody(
        children: <Widget>[
          PageTitle('Customers', subtitle: widget.account.isAdmin ? 'Everyone with a customer account.' : 'Customers who own vehicles assigned to you.'),
          Panel(
            title: '${items.length} customer${items.length == 1 ? '' : 's'}',
            actions: <Widget>[
              SizedBox(
                width: 300,
                child: TextField(
                  controller: _search,
                  decoration: inputStyle('Search name, email or phone', suffix: const Icon(Icons.search)),
                  onSubmitted: (_) => setState(() {}),
                ),
              ),
              if (widget.account.isAdmin)
                OutlinedButton.icon(
                  onPressed: () => openExternal(context, ApiClient.instance.uri('/api/customers/export')),
                  icon: const Icon(Icons.download_outlined),
                  label: const Text('Export CSV'),
                ),
            ],
            child: items.isEmpty
                ? const EmptyState('No customers found.', icon: Icons.people_outline)
                : RecordTable(
                    columns: <String>['Name', 'Email', 'Phone', 'Vehicles', 'Paid', 'Joined', 'Status', ''],
                    rows: items
                        .map(
                          (Json c) => <Widget>[
                            Text(text(c['full_name']), style: const TextStyle(fontWeight: FontWeight.w600)),
                            SelectableText(text(c['email'])),
                            Text(text(c['phone'])),
                            Text(text(c['vehicle_count'])),
                            Text(text(c['successful_payments'])),
                            Text(formatDate(c['created_at'])),
                            Pill(statusTone(c['status'])),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                if ('${c['phone'] ?? ''}'.trim().isNotEmpty)
                                  IconButton(
                                    tooltip: 'Message',
                                    icon: const Icon(Icons.sms_outlined, size: 18),
                                    onPressed: () => showSendMessageDialog(context, destination: '${c['phone']}'),
                                  ),
                                if (widget.account.isAdmin) TextButton(onPressed: () => setTemporaryPassword(context, c), child: const Text('Set password')),
                                if (widget.account.isAdmin)
                                  TextButton(
                                    onPressed: () => _setStatus(c, c['status'] == 'active' ? 'blocked' : 'active'),
                                    child: Text(c['status'] == 'active' ? 'Block' : 'Activate'),
                                  ),
                              ],
                            ),
                          ],
                        )
                        .toList(),
                    onTap: (int i) async {
                      await Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => CustomerDetailScreen(account: widget.account, customerId: '${items[i]['id']}'),
                        ),
                      );
                      if (mounted) setState(() => _reload++);
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

/// One customer: profile, vehicles (staff see only their assigned ones), payments and recent activity.
class CustomerDetailScreen extends StatelessWidget {
  const CustomerDetailScreen({super.key, required this.account, required this.customerId});
  final Account account;
  final String customerId;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Customer')),
      body: Loader<Json>(
        load: () => ApiClient.instance.getMap('/api/customers/$customerId'),
        builder: (BuildContext context, Json data, Future<void> Function() reload) {
          final Json c = asMap(data['customer']);
          final List<Json> vehicles = asMaps(data['vehicles']);
          final List<Json> payments = asMaps(data['payments']);
          final List<Json> activity = asMaps(data['activity']);
          return PageBody(
            maxWidth: 980,
            children: <Widget>[
              Panel(
                title: text(c['full_name']),
                actions: <Widget>[
                  Pill(statusTone(c['status'])),
                  if ('${c['phone'] ?? ''}'.trim().isNotEmpty)
                    OutlinedButton.icon(
                      onPressed: () => showSendMessageDialog(context, destination: '${c['phone']}'),
                      icon: const Icon(Icons.sms_outlined),
                      label: const Text('Message'),
                    ),
                  if (account.isAdmin) TextButton(onPressed: () => setTemporaryPassword(context, c), child: const Text('Set password')),
                ],
                child: Wrap(
                  children: <Widget>[
                    Field('Mobile', text(c['phone'])),
                    Field('Email', text(c['email'])),
                    Field('Joined', formatDate(c['created_at'])),
                    Field('Terms accepted', c['terms_accepted_at'] == null ? 'No' : formatDate(c['terms_accepted_at'])),
                    Field('WhatsApp reminders', c['whatsapp_opt_in'] == true ? 'On' : 'Off'),
                  ],
                ),
              ),
              CustomerLicencePanel(customerId: customerId),
              Panel(
                title: 'Vehicles (${vehicles.length})',
                child: vehicles.isEmpty
                    ? const EmptyState('No vehicles.', icon: Icons.directions_car_outlined)
                    : RecordTable(
                        columns: const <String>['Registration', 'Class', 'Insurance', 'Fitness', 'PUC', 'Staff', 'Approval'],
                        rows: vehicles
                            .map(
                              (Json v) => <Widget>[
                                Text(text(v['vehicle_number']), style: const TextStyle(fontWeight: FontWeight.w700)),
                                Text(text(v['vehicle_class'])),
                                Pill(validityOf(v['insurance_valid_until'])),
                                Pill(validityOf(v['fitness_valid_until'])),
                                Pill(validityOf(v['pucc_valid_until'])),
                                Text(text(v['assigned_staff_name'])),
                                Pill(statusTone(v['approval_status'])),
                              ],
                            )
                            .toList(),
                        onTap: (int i) async {
                          final bool? changed = await Navigator.of(context).push<bool>(
                            MaterialPageRoute<bool>(
                              builder: (_) => ManagementVehicleDetail(account: account, vehicle: vehicles[i]),
                            ),
                          );
                          if (changed == true) reload();
                        },
                      ),
              ),
              Panel(
                title: 'Payments',
                child: payments.isEmpty
                    ? const EmptyState('No payments yet.', icon: Icons.receipt_long_outlined)
                    : RecordTable(
                        columns: const <String>['Date', 'Vehicle', 'Amount', 'Type', 'Reference', 'Status'],
                        rows: payments
                            .map(
                              (Json p) => <Widget>[
                                Text(formatDate(p['created_at'])),
                                Text(text(p['vehicle_number'])),
                                Text(formatMoney(p['amount'])),
                                Text(humanize('${p['payment_type'] ?? ''}')),
                                SelectableText(text(p['reference'])),
                                Pill(statusTone(p['status'])),
                              ],
                            )
                            .toList(),
                      ),
              ),
              Panel(
                title: 'Recent activity',
                child: activity.isEmpty
                    ? const EmptyState('No activity recorded.', icon: Icons.history)
                    : Column(
                        children: activity
                            .map(
                              (Json a) => ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: const Icon(Icons.history, size: 18),
                                title: Text(text(a['description'])),
                                subtitle: Text('${humanize('${a['action'] ?? ''}')} · ${formatDateTime(a['created_at'])}'),
                              ),
                            )
                            .toList(),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Admin and staff accounts, staff performance and territories.
class TeamPage extends StatefulWidget {
  const TeamPage({super.key, required this.account});
  final Account account;

  @override
  State<TeamPage> createState() => _TeamPageState();
}

class _TeamPageState extends State<TeamPage> {
  int _reload = 0;

  Future<void> _add() async {
    final bool? created = await showDialog<bool>(context: context, builder: (_) => const _AddStaffDialog());
    if (created == true) {
      setState(() => _reload++);
      if (mounted) showMessage(context, 'Staff account created. Share the temporary password securely.');
    }
  }

  Future<void> _setStatus(Json member, String status) async {
    if (status != 'active' &&
        !await confirm(
          context,
          'Deactivate ${text(member['full_name'])}?',
          'They will no longer be able to sign in. Their vehicles stay assigned until you reassign them.',
          action: 'Deactivate',
          destructive: true,
        )) {
      return;
    }
    if (!mounted) return;
    final bool ok = await runAction(
      context,
      () => ApiClient.instance.patch('/api/accounts/${member['id']}/status', <String, dynamic>{'status': status}),
      success: 'Account updated.',
    );
    if (ok) setState(() => _reload++);
  }

  Future<void> _territory(Json member) async {
    final String? value = await promptText(
      context,
      'Territory for ${text(member['full_name'])}',
      label: 'Area, district or route',
      initial: '${member['territory'] ?? ''}',
      required: false,
    );
    if (value == null || !mounted) return;
    final bool ok = await runAction(
      context,
      () => ApiClient.instance.patch('/api/accounts/${member['id']}/territory', <String, dynamic>{'territory': value}),
      success: 'Territory saved.',
    );
    if (ok) setState(() => _reload++);
  }

  @override
  Widget build(BuildContext context) {
    return Loader<(List<Json>, List<Json>)>(
      reloadKey: _reload,
      load: () async => (await ApiClient.instance.items('/api/team'), await ApiClient.instance.items('/api/team/performance')),
      builder: (BuildContext context, (List<Json>, List<Json>) data, Future<void> Function() reload) {
        final Map<String, Json> perf = <String, Json>{for (final Json p in data.$2) '${p['id']}': p};
        return PageBody(
          children: <Widget>[
            const PageTitle('Team', subtitle: 'Admin and staff accounts. Staff work only on vehicles assigned to them.'),
            Panel(
              title: 'Accounts',
              actions: <Widget>[FilledButton.icon(onPressed: _add, icon: const Icon(Icons.person_add_alt), label: const Text('Add staff member'))],
              child: data.$1.isEmpty
                  ? const EmptyState('No team members yet.')
                  : RecordTable(
                      columns: const <String>['Name', 'Email', 'Phone', 'Role', 'Territory', 'Vehicles', 'This month', 'Last sign-in', 'Status', ''],
                      rows: data.$1.map((Json m) {
                        final Json p = perf['${m['id']}'] ?? <String, dynamic>{};
                        final bool self = '${m['id']}' == widget.account.id;
                        return <Widget>[
                          Text(text(m['full_name']), style: const TextStyle(fontWeight: FontWeight.w600)),
                          SelectableText(text(m['email'])),
                          Text(text(m['phone'])),
                          Text(humanize('${m['role'] ?? ''}')),
                          Text(m['role'] == 'staff' ? text(p['territory']) : '-'),
                          Text(m['role'] == 'staff' ? text(p['assigned_vehicles']) : '-'),
                          Text(
                            m['role'] == 'staff'
                                ? '${p['vehicles_added'] ?? 0} added · ${p['messages_sent'] ?? 0} msgs · ${p['completed_renewals'] ?? 0} renewals'
                                : '-',
                          ),
                          Text(formatDateTime(m['last_login_at'])),
                          Pill(statusTone(m['status'])),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              if (m['role'] == 'staff') TextButton(onPressed: () => _territory(m), child: const Text('Territory')),
                              if (!self) TextButton(onPressed: () => setTemporaryPassword(context, m), child: const Text('Set password')),
                              if (!self)
                                TextButton(
                                  onPressed: () => _setStatus(m, m['status'] == 'active' ? 'inactive' : 'active'),
                                  child: Text(m['status'] == 'active' ? 'Deactivate' : 'Activate'),
                                ),
                            ],
                          ),
                        ];
                      }).toList(),
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _AddStaffDialog extends StatefulWidget {
  const _AddStaffDialog();

  @override
  State<_AddStaffDialog> createState() => _AddStaffDialogState();
}

class _AddStaffDialogState extends State<_AddStaffDialog> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _email = TextEditingController();
  final TextEditingController _phone = TextEditingController();
  final TextEditingController _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final TextEditingController c in <TextEditingController>[_name, _email, _phone, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ApiClient.instance.post('/api/team', <String, dynamic>{
        'full_name': _name.text.trim(),
        'email': _email.text.trim(),
        'phone': _phone.text.trim(),
        'password': _password.text,
      });
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add a staff member'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (_error != null) Notice(_error!),
            TextField(controller: _name, decoration: inputStyle('Full name')),
            const SizedBox(height: 12),
            TextField(controller: _email, keyboardType: TextInputType.emailAddress, decoration: inputStyle('Email')),
            const SizedBox(height: 12),
            TextField(controller: _phone, keyboardType: TextInputType.phone, decoration: inputStyle('Phone')),
            const SizedBox(height: 12),
            TextField(
              controller: _password,
              obscureText: true,
              decoration: inputStyle('Temporary password', helper: 'At least 12 characters. They can change it in Profile.'),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
        FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? 'Creating...' : 'Create account')),
      ],
    );
  }
}

/// A staff member's own numbers for this month.
class PerformancePage extends StatelessWidget {
  const PerformancePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Loader<List<Json>>(
      load: () => ApiClient.instance.items('/api/team/performance'),
      builder: (BuildContext context, List<Json> items, Future<void> Function() reload) {
        final Json p = items.isEmpty ? <String, dynamic>{} : items.first;
        return PageBody(
          children: <Widget>[
            PageTitle('My performance', subtitle: 'This month. Territory: ${text(p['territory'])}'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                StatCard(label: 'Assigned vehicles', value: text(p['assigned_vehicles']), icon: Icons.directions_car_outlined),
                StatCard(label: 'Vehicles added', value: text(p['vehicles_added']), icon: Icons.add_road),
                StatCard(label: 'Messages sent', value: text(p['messages_sent']), icon: Icons.forum_outlined, color: kAccent),
                StatCard(label: 'Renewals completed', value: text(p['completed_renewals']), icon: Icons.task_alt, color: kAccent),
                StatCard(label: 'Open follow-ups', value: text(p['pending_followups']), icon: Icons.pending_actions_outlined, color: const Color(0xFFB54708)),
              ],
            ),
          ],
        );
      },
    );
  }
}
