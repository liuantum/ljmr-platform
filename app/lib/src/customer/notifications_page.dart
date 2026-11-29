import 'package:material_ui/material_ui.dart' hide Text;

import '../core/api.dart';
import '../core/downloads.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/widgets.dart';
import 'ui.dart';
import 'vehicles.dart';

/// Inbox: renewal reminders, payment and renewal updates, approvals and offers. Tabs: All, Reminders, Updates.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  int _reload = 0;

  Future<void> _readAll() async {
    final bool ok = await runAction(context, () => ApiClient.instance.post('/api/customer/notifications/read', <String, dynamic>{}));
    if (ok && mounted) setState(() => _reload++);
  }

  Future<void> _open(Json n, List<Json> vehicles) async {
    if (n['read_at'] == null) {
      try {
        await ApiClient.instance.post('/api/customer/notifications/read', <String, dynamic>{'id': '${n['id']}'});
      } on ApiException {
        // Opening the item matters more than the read mark.
      }
    }
    if (!mounted) return;
    final Json data = asMap(n['data']);
    final String url = '${data['url'] ?? ''}';
    final Json vehicle = vehicles.firstWhere((Json v) => '${v['id']}' == '${data['vehicle_id']}', orElse: () => <String, dynamic>{});
    if (n['kind'] == 'promotion' && url.startsWith('https://')) {
      await openExternal(context, Uri.parse(url));
    } else if (vehicle.isNotEmpty) {
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => VehicleDetailScreen(vehicle: vehicle)));
    }
    if (mounted) setState(() => _reload++);
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: redAppBar(
          'Notifications',
          actions: <Widget>[
            TextButton(
              onPressed: _readAll,
              style: TextButton.styleFrom(foregroundColor: Colors.white),
              child: const Text('Mark all read'),
            ),
          ],
          bottom: const TabBar(
            labelColor: Colors.white,
            unselectedLabelColor: Color(0xFFFFD6D1),
            indicatorColor: Colors.white,
            tabs: <Widget>[
              Tab(text: 'All'),
              Tab(text: 'Reminders'),
              Tab(text: 'Updates'),
            ],
          ),
        ),
        body: Loader<(List<Json>, List<Json>)>(
          reloadKey: _reload,
          load: () async => (await ApiClient.instance.items('/api/customer/notifications'), await loadMyVehicles()),
          builder: (BuildContext context, (List<Json>, List<Json>) data, Future<void> Function() reload) {
            final List<Json> all = data.$1;
            Widget list(List<Json> items, String empty) => items.isEmpty
                ? ListView(children: <Widget>[EmptyState(empty, icon: Icons.notifications_none)])
                : PageBody(
                    maxWidth: 760,
                    children: <Widget>[for (final Json n in items) _NotificationTile(item: n, onTap: () => _open(n, data.$2))],
                  );
            return TabBarView(
              children: <Widget>[
                list(all, 'No notifications yet.'),
                list(all.where((Json n) => n['kind'] == 'reminder').toList(), 'No renewal reminders. Everything is up to date.'),
                list(all.where((Json n) => n['kind'] != 'reminder').toList(), 'No updates yet.'),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _NotificationTile extends StatelessWidget {
  const _NotificationTile({required this.item, required this.onTap});
  final Json item;
  final VoidCallback onTap;

  static (IconData, Color) _look(String kind) => switch (kind) {
    'reminder' => (Icons.event_note_outlined, const Color(0xFFD92D20)),
    'payment' => (Icons.check_circle_outline, const Color(0xFF067647)),
    'renewal' => (Icons.autorenew, const Color(0xFF175CD3)),
    'vehicle' => (Icons.directions_car_outlined, const Color(0xFF175CD3)),
    'promotion' => (Icons.local_offer_outlined, const Color(0xFFF79009)),
    _ => (Icons.info_outline, kMuted),
  };

  @override
  Widget build(BuildContext context) {
    final (IconData icon, Color color) = _look('${item['kind']}');
    final bool unread = item['read_at'] == null;
    return SoftCard(
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: color.withValues(alpha: 0.1), shape: BoxShape.circle),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(text(item['title']), style: TextStyle(fontWeight: unread ? FontWeight.w800 : FontWeight.w600)),
                    ),
                    Text(timeAgo(item['created_at']), style: const TextStyle(color: kMuted, fontSize: 12)),
                  ],
                ),
                const SizedBox(height: 2),
                Text(text(item['body']), style: const TextStyle(color: kMuted, fontSize: 13)),
              ],
            ),
          ),
          if (unread)
            Container(
              width: 8,
              height: 8,
              margin: const EdgeInsets.only(left: 8, top: 6),
              decoration: const BoxDecoration(color: kBrand, shape: BoxShape.circle),
            ),
        ],
      ),
    );
  }
}
