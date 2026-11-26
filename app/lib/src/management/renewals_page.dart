import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/session.dart';
import '../core/widgets.dart';
import 'messaging.dart';

const List<(String, String)> kRenewalStatuses = <(String, String)>[
  ('new', 'New'),
  ('assigned', 'Assigned'),
  ('in_progress', 'In progress'),
  ('completed', 'Completed'),
  ('declined', 'Declined'),
];

/// Renewal requests sent by customers. Admin sees all and can assign; staff see their own.
class RenewalRequestsPage extends StatefulWidget {
  const RenewalRequestsPage({super.key, required this.account});
  final Account account;

  @override
  State<RenewalRequestsPage> createState() => _RenewalRequestsPageState();
}

class _RenewalRequestsPageState extends State<RenewalRequestsPage> {
  int _reload = 0;
  bool _openOnly = true;
  List<Json> _staff = <Json>[];

  @override
  void initState() {
    super.initState();
    if (widget.account.isAdmin) {
      ApiClient.instance
          .items('/api/team')
          .then((List<Json> t) {
            if (mounted) setState(() => _staff = t.where((Json x) => x['role'] == 'staff' && x['status'] == 'active').toList());
          })
          .catchError((Object _) {});
    }
  }

  Future<void> _update(Json item, {String? status, String? staffId, String? note}) async {
    final bool ok = await runAction(
      context,
      () => ApiClient.instance.patch('/api/renewal-requests/${item['id']}', <String, dynamic>{
        'status': status ?? item['status'],
        'assigned_staff_id': ?staffId,
        'staff_note': ?note,
      }),
      success: 'Request updated.',
    );
    if (ok) setState(() => _reload++);
  }

  @override
  Widget build(BuildContext context) {
    return Loader<List<Json>>(
      reloadKey: _reload,
      load: () => ApiClient.instance.items('/api/renewal-requests'),
      builder: (BuildContext context, List<Json> all, Future<void> Function() reload) {
        final List<Json> items = _openOnly ? all.where((Json r) => <String>['new', 'assigned', 'in_progress'].contains('${r['status']}')).toList() : all;
        return PageBody(
          children: <Widget>[
            const PageTitle('Renewal requests', subtitle: 'Customers asking for help renewing a document.'),
            Panel(
              actions: <Widget>[FilterChip(label: const Text('Open only'), selected: _openOnly, onSelected: (bool v) => setState(() => _openOnly = v))],
              title: '${items.length} request${items.length == 1 ? '' : 's'}',
              child: items.isEmpty
                  ? const EmptyState('No renewal requests.', icon: Icons.autorenew)
                  : Column(
                      children: items
                          .map(
                            (Json r) => Card(
                              elevation: 0,
                              color: const Color(0xFFF9FAFB),
                              margin: const EdgeInsets.only(bottom: 12),
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: <Widget>[
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 8,
                                      crossAxisAlignment: WrapCrossAlignment.center,
                                      children: <Widget>[
                                        Text('${text(r['vehicle_number'])} · ${text(r['document_key'])}', style: const TextStyle(fontWeight: FontWeight.w700)),
                                        Pill(statusTone(r['status'])),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      '${text(r['customer_name'])} · ${text(r['customer_phone'])} · requested ${formatDate(r['created_at'])}',
                                      style: const TextStyle(color: kMuted),
                                    ),
                                    if ('${r['customer_note'] ?? ''}'.trim().isNotEmpty) Text('Customer note: ${r['customer_note']}'),
                                    if ('${r['staff_note'] ?? ''}'.trim().isNotEmpty) Text('Staff note: ${r['staff_note']}'),
                                    if (widget.account.isAdmin) Text('Assigned to: ${text(r['staff_name'])}', style: const TextStyle(color: kMuted)),
                                    const SizedBox(height: 8),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 8,
                                      crossAxisAlignment: WrapCrossAlignment.center,
                                      children: <Widget>[
                                        SizedBox(
                                          width: 200,
                                          child: Select<String>(
                                            label: 'Status',
                                            value: '${r['status']}',
                                            items: kRenewalStatuses,
                                            onChanged: (String? v) {
                                              if (v != null && v != r['status']) _update(r, status: v);
                                            },
                                          ),
                                        ),
                                        if (widget.account.isAdmin)
                                          SizedBox(
                                            width: 220,
                                            child: Select<String?>(
                                              label: 'Assign to',
                                              value: r['assigned_staff_id'] == null ? null : '${r['assigned_staff_id']}',
                                              items: <(String?, String)>[(null, 'Unassigned'), ..._staff.map((Json s) => ('${s['id']}', text(s['full_name'])))],
                                              onChanged: (String? v) {
                                                if (v != null) _update(r, staffId: v, status: r['status'] == 'new' ? 'assigned' : null);
                                              },
                                            ),
                                          ),
                                        OutlinedButton.icon(
                                          onPressed: () async {
                                            final String? note = await promptText(
                                              context,
                                              'Staff note',
                                              label: 'Note',
                                              initial: '${r['staff_note'] ?? ''}',
                                              lines: 3,
                                            );
                                            if (note != null) _update(r, note: note);
                                          },
                                          icon: const Icon(Icons.note_alt_outlined),
                                          label: const Text('Note'),
                                        ),
                                        if ('${r['customer_phone'] ?? ''}'.trim().isNotEmpty)
                                          OutlinedButton.icon(
                                            onPressed: () => showSendMessageDialog(
                                              context,
                                              destination: '${r['customer_phone']}',
                                              message:
                                                  'Hello ${text(r['customer_name'])}, this is JMR Transport Services about your ${text(r['document_key'])} renewal for ${text(r['vehicle_number'])}.',
                                            ),
                                            icon: const Icon(Icons.sms_outlined),
                                            label: const Text('Message'),
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          )
                          .toList(),
                    ),
            ),
          ],
        );
      },
    );
  }
}

/// Documents expiring soon or recently expired across the vehicles the user can see.
class RemindersPage extends StatefulWidget {
  const RemindersPage({super.key});

  @override
  State<RemindersPage> createState() => _RemindersPageState();
}

class _RemindersPageState extends State<RemindersPage> {
  String _window = 'soon';

  @override
  Widget build(BuildContext context) {
    return Loader<List<Json>>(
      load: () => ApiClient.instance.items('/api/reminders'),
      builder: (BuildContext context, List<Json> all, Future<void> Function() reload) {
        final List<Json> items = all.where((Json r) {
          final int days = int.tryParse('${r['days_left']}') ?? 0;
          switch (_window) {
            case 'expired':
              return days < 0;
            case 'week':
              return days >= 0 && days <= 7;
            default:
              return days >= 0 && days <= 30;
          }
        }).toList();
        return PageBody(
          children: <Widget>[
            const PageTitle('Renewal reminders', subtitle: 'Document dates from 30 days ago to 60 days ahead.'),
            Panel(
              title: '${items.length} document${items.length == 1 ? '' : 's'}',
              actions: <Widget>[
                SegmentedButton<String>(
                  segments: const <ButtonSegment<String>>[
                    ButtonSegment<String>(value: 'week', label: Text('7 days')),
                    ButtonSegment<String>(value: 'soon', label: Text('30 days')),
                    ButtonSegment<String>(value: 'expired', label: Text('Expired')),
                  ],
                  selected: <String>{_window},
                  onSelectionChanged: (Set<String> v) => setState(() => _window = v.first),
                ),
              ],
              child: items.isEmpty
                  ? const EmptyState('Nothing in this window.', icon: Icons.event_available_outlined)
                  : RecordTable(
                      columns: const <String>['Vehicle', 'Owner', 'Document', 'Expires', 'Days left', ''],
                      rows: items.map((Json r) {
                        final int days = int.tryParse('${r['days_left']}') ?? 0;
                        return <Widget>[
                          Text(text(r['vehicle_number']), style: const TextStyle(fontWeight: FontWeight.w700)),
                          Text(text(r['owner_name'])),
                          Text(text(r['document_key'])),
                          Text(formatDate(r['expires_on'])),
                          Pill(days < 0 ? Tone.bad('${-days} days ago') : (days <= 7 ? Tone.warn('$days days') : Tone.neutral('$days days'))),
                          '${r['owner_phone'] ?? ''}'.trim().isEmpty
                              ? const Text('No phone', style: TextStyle(color: kMuted))
                              : TextButton.icon(
                                  onPressed: () => showSendMessageDialog(
                                    context,
                                    destination: '${r['owner_phone']}',
                                    message:
                                        'Hello ${text(r['owner_name'])}, ${text(r['document_key'])} for vehicle ${text(r['vehicle_number'])} ${days < 0 ? 'expired on' : 'expires on'} ${formatDate(r['expires_on'])}. Please contact JMR Transport Services to renew.',
                                  ),
                                  icon: const Icon(Icons.send_outlined, size: 16),
                                  label: const Text('Remind'),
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
