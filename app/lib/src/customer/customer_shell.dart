import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/ads.dart';
import '../core/api.dart';
import '../core/downloads.dart';
import '../core/format.dart';
import '../core/reminders.dart';
import '../core/session.dart';
import '../core/widgets.dart';
import '../public/public_shell.dart' show ContactPage;
import 'challans_page.dart';
import 'checkout.dart';
import 'documents_page.dart';
import 'get_rc_page.dart';
import 'licence_page.dart';
import 'notifications_page.dart';
import 'profile_page.dart';
import 'reminder_banner.dart';
import 'ui.dart';
import 'vehicles.dart';
import 'wallet_page.dart';

// The staff and admin portals reuse these.
export 'challans_page.dart' show ChallanList;
export 'vehicles.dart' show VehicleFacts;

/// Customer app (Android, iOS and web): home, vehicles, e-Challans, dues & payments, and profile.
class CustomerShell extends StatefulWidget {
  const CustomerShell({super.key, required this.account});
  final Account account;

  @override
  State<CustomerShell> createState() => _CustomerShellState();
}

class _CustomerShellState extends State<CustomerShell> with WidgetsBindingObserver {
  int _index = 0;
  int _generation = 0;
  int _unread = 0;

  static const List<(String, IconData, IconData)> _tabs = <(String, IconData, IconData)>[
    ('Home', Icons.home_outlined, Icons.home),
    ('Vehicles', Icons.directions_car_outlined, Icons.directions_car),
    ('Challans', Icons.receipt_long_outlined, Icons.receipt_long),
    ('Payments', Icons.account_balance_wallet_outlined, Icons.account_balance_wallet),
    ('Profile', Icons.person_outline, Icons.person),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshUnread();
    // Expiry reminders are scheduled on the phone from the customer's vehicle dates, and kept fresh in the background.
    LocalReminders.instance.sync();
    LocalReminders.instance.startBackgroundRefresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Coming back to the app picks up renewals done in the meantime.
    if (state == AppLifecycleState.resumed) LocalReminders.instance.sync();
  }

  void _changed() {
    setState(() => _generation++);
    _refreshUnread();
    LocalReminders.instance.sync();
  }

  Future<void> _refreshUnread() async {
    try {
      final Json o = await ApiClient.instance.getMap('/api/customer/overview');
      if (mounted) setState(() => _unread = int.tryParse('${o['unread_notifications']}') ?? 0);
    } on ApiException {
      // The badge is optional.
    }
  }

  Future<void> _openNotifications() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const NotificationsScreen()));
    _changed();
  }

  void _go(int index) => setState(() => _index = index);

  @override
  Widget build(BuildContext context) {
    final bool wide = MediaQuery.sizeOf(context).width >= 900;
    final List<Widget> pages = <Widget>[
      HomePage(
        account: widget.account,
        reloadKey: _generation,
        onChanged: _changed,
        onOpenVehicles: () => _go(1),
        onOpenChallans: () => _go(2),
        onOpenPayments: () => _go(3),
        onOpenNotifications: _openNotifications,
      ),
      VehiclesPage(reloadKey: _generation, onChanged: _changed),
      ChallansPage(reloadKey: _generation, onChanged: _changed),
      PaymentsPage(reloadKey: _generation, onChanged: _changed, onOpenChallans: () => _go(2)),
      ProfileHub(
        reloadKey: _generation,
        onOpenVehicles: () => _go(1),
        onOpenPayments: () => _go(3),
        onOpenNotifications: _openNotifications,
        onChanged: _changed,
      ),
    ];
    final Widget body = IndexedStack(index: _index, children: pages);
    final bool home = _index == 0;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: kBrand,
        foregroundColor: Colors.white,
        surfaceTintColor: kBrand,
        toolbarHeight: home ? 68 : kToolbarHeight,
        title: home
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('Hello, ${widget.account.firstName}!', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 20)),
                  const Text('Drive safe · Stay compliant', style: TextStyle(fontSize: 13, color: Color(0xFFFFD6D1))),
                ],
              )
            : Text(_index == 1 ? 'My vehicles' : (_index == 2 ? 'e-Challan tracker' : _tabs[_index].$1), style: const TextStyle(fontWeight: FontWeight.w700)),
        actions: <Widget>[
          IconButton(
            tooltip: _unread == 0 ? 'Notifications' : 'Notifications, $_unread unread',
            onPressed: _openNotifications,
            icon: Badge(
              isLabelVisible: _unread > 0,
              label: Text('$_unread'),
              backgroundColor: Colors.white,
              textColor: kBrand,
              child: const Icon(Icons.notifications_outlined),
            ),
          ),
          if (wide) IconButton(tooltip: 'Refresh', onPressed: _changed, icon: const Icon(Icons.refresh)),
          const SizedBox(width: 4),
        ],
      ),
      body: AdLayer(
        child: Column(
          children: <Widget>[
            // Shown only while notifications are blocked on the phone.
            const ReminderPermissionBanner(),
            Expanded(
              child: wide
                  ? Row(
                      children: <Widget>[
                        NavigationRail(
                          selectedIndex: _index,
                          labelType: NavigationRailLabelType.all,
                          indicatorColor: kBrand.withValues(alpha: 0.12),
                          selectedIconTheme: const IconThemeData(color: kBrand),
                          selectedLabelTextStyle: const TextStyle(color: kBrand, fontWeight: FontWeight.w700),
                          onDestinationSelected: _go,
                          destinations: _tabs
                              .map(((String, IconData, IconData) t) => NavigationRailDestination(icon: Icon(t.$2), selectedIcon: Icon(t.$3), label: Text(t.$1)))
                              .toList(),
                        ),
                        const VerticalDivider(width: 1),
                        Expanded(child: body),
                      ],
                    )
                  : body,
            ),
          ],
        ),
      ),
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              selectedIndex: _index,
              onDestinationSelected: _go,
              destinations: _tabs
                  .map(((String, IconData, IconData) t) => NavigationDestination(icon: Icon(t.$2), selectedIcon: Icon(t.$3), label: t.$1))
                  .toList(),
            ),
    );
  }
}

/// Home: offers, quick stats, quick actions and upcoming renewals.
class HomePage extends StatelessWidget {
  const HomePage({
    super.key,
    required this.account,
    required this.reloadKey,
    required this.onChanged,
    required this.onOpenVehicles,
    required this.onOpenChallans,
    required this.onOpenPayments,
    required this.onOpenNotifications,
  });
  final Account account;
  final Object reloadKey;
  final VoidCallback onChanged;
  final VoidCallback onOpenVehicles;
  final VoidCallback onOpenChallans;
  final VoidCallback onOpenPayments;
  final VoidCallback onOpenNotifications;

  Future<void> _addVehicle(BuildContext context) async {
    final bool? added = await Navigator.of(context).push<bool>(MaterialPageRoute<bool>(builder: (_) => const AddVehicleScreen()));
    if (added == true) {
      onChanged();
      if (context.mounted) showMessage(context, 'Vehicle submitted. We will review it shortly.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Loader<(Json, List<Json>, List<Json>)>(
      reloadKey: reloadKey,
      load: () async => (
        await ApiClient.instance.getMap('/api/customer/overview'),
        await loadMyVehicles(),
        await ApiClient.instance.items('/api/public/promotions').catchError((Object _) => <Json>[]),
      ),
      builder: (BuildContext context, (Json, List<Json>, List<Json>) data, Future<void> Function() reload) {
        final Json o = data.$1;
        final List<Json> vehicles = data.$2;
        final List<(Json, String, String, int)> due = <(Json, String, String, int)>[];
        for (final Json v in vehicles) {
          for (final List<String> d in kCustomerDocuments) {
            final int? days = daysUntil(v[d[1]]);
            if (days != null && days <= 45) due.add((v, d[0], d[2], days));
          }
        }
        due.sort(((Json, String, String, int) a, (Json, String, String, int) b) => a.$4.compareTo(b.$4));
        final int expiring = (int.tryParse('${o['expiring_soon']}') ?? 0);
        final int expired = (int.tryParse('${o['expired']}') ?? 0);
        return PageBody(
          maxWidth: 900,
          children: <Widget>[
            _AdSlider(promotions: data.$3, onAddVehicle: () => _addVehicle(context), onOpenChallans: onOpenChallans, onOpenVehicles: onOpenVehicles),
            const SizedBox(height: 4),
            SectionTitle('Quick stats', action: 'View all', onAction: onOpenVehicles),
            LayoutBuilder(
              builder: (BuildContext context, BoxConstraints c) {
                final int columns = c.maxWidth >= 640 ? 4 : 2;
                final double w = (c.maxWidth - 12 * (columns - 1)) / columns;
                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: <Widget>[
                    _StatTile(
                      width: w,
                      color: const Color(0xFF12B76A),
                      icon: Icons.directions_car,
                      label: 'Total vehicles',
                      value: text(o['vehicles']),
                      onTap: onOpenVehicles,
                    ),
                    _StatTile(
                      width: w,
                      color: const Color(0xFFF79009),
                      icon: Icons.event_busy,
                      label: 'Expiring soon',
                      value: '$expiring',
                      note: expired > 0 ? '$expired expired' : null,
                      onTap: onOpenVehicles,
                    ),
                    _StatTile(
                      width: w,
                      color: const Color(0xFF2E90FA),
                      icon: Icons.receipt_long,
                      label: 'Active challans',
                      value: text(o['open_challans']),
                      onTap: onOpenChallans,
                    ),
                    _StatTile(
                      width: w,
                      color: const Color(0xFF7A5AF8),
                      icon: Icons.account_balance_wallet,
                      label: 'Fines due',
                      value: formatMoney(o['challan_amount']),
                      onTap: onOpenPayments,
                    ),
                  ],
                );
              },
            ),
            const SectionTitle('Quick actions'),
            SoftCard(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: <Widget>[
                  _QuickAction(icon: Icons.add_circle, label: 'Add vehicle', onTap: () => _addVehicle(context)),
                  _QuickAction(
                    icon: Icons.credit_card,
                    label: 'Get RC',
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const GetRcScreen())),
                  ),
                  _QuickAction(
                    icon: Icons.account_balance_wallet,
                    label: 'Wallet',
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const WalletScreen())),
                  ),
                  _QuickAction(icon: Icons.fact_check, label: 'Check fines', onTap: onOpenChallans),
                  _QuickAction(
                    icon: Icons.folder_copy,
                    label: 'Documents',
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const DocumentsScreen())),
                  ),
                  _QuickAction(icon: Icons.notifications_active, label: 'Alerts', onTap: onOpenNotifications),
                ],
              ),
            ),
            SectionTitle('Upcoming renewals', action: due.isEmpty ? null : 'My vehicles', onAction: onOpenVehicles),
            if (vehicles.isEmpty)
              SoftCard(
                child: Column(
                  children: <Widget>[
                    const EmptyState('Add your first vehicle to track insurance, fitness, PUC, tax and permit dates.', icon: Icons.directions_car_outlined),
                    FilledButton.icon(onPressed: () => _addVehicle(context), icon: const Icon(Icons.add), label: const Text('Add vehicle')),
                  ],
                ),
              )
            else if (due.isEmpty)
              const SoftCard(child: EmptyState('Nothing due in the next 45 days.', icon: Icons.verified_outlined))
            else
              for (final (Json, String, String, int) d in due.take(6))
                SoftCard(
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => VehicleDetailScreen(vehicle: d.$1, onChanged: onChanged),
                    ),
                  ),
                  child: Row(
                    children: <Widget>[
                      VehicleAvatar(size: 40, color: documentTone(d.$4).color),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text('${text(d.$1['vehicle_number'])} · ${d.$2}', style: const TextStyle(fontWeight: FontWeight.w700)),
                            Text(expiryPhrase(d.$4), style: TextStyle(color: documentTone(d.$4).color, fontSize: 13)),
                          ],
                        ),
                      ),
                      if (renewalIsOpen(d.$1, d.$3))
                        InkWell(
                          onTap: () => showRenewalStatus(context, d.$1, d.$3),
                          child: Pill(renewalTone(renewalStatusOf(d.$1, d.$3))),
                        )
                      else
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8)),
                          onPressed: () => renewVehicle(context, d.$1, document: d.$3, onDone: onChanged),
                          child: const Text('Renew'),
                        ),
                    ],
                  ),
                ),
          ],
        );
      },
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({required this.width, required this.color, required this.icon, required this.label, required this.value, this.note, this.onTap});
  final double width;
  final Color color;
  final IconData icon;
  final String label;
  final String value;
  final String? note;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: Material(
        color: color,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Icon(icon, color: Colors.white, size: 22),
                    const Spacer(),
                    if (note != null)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.25), borderRadius: BorderRadius.circular(10)),
                        child: Text(
                          note!,
                          style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                ),
                Text(
                  value,
                  style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(color: kBrand.withValues(alpha: 0.08), shape: BoxShape.circle),
              child: Icon(icon, color: kBrand),
            ),
            const SizedBox(height: 6),
            Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}

/// Landscape ads slider at the top of Home. Shows the admin's live Promotions; when there are none,
/// it shows JMR's own service slides. Swipes by itself every 5 seconds and can be swiped by hand.
class _AdSlider extends StatefulWidget {
  const _AdSlider({required this.promotions, required this.onAddVehicle, required this.onOpenChallans, required this.onOpenVehicles});
  final List<Json> promotions;
  final VoidCallback onAddVehicle;
  final VoidCallback onOpenChallans;
  final VoidCallback onOpenVehicles;

  @override
  State<_AdSlider> createState() => _AdSliderState();
}

class _AdSliderState extends State<_AdSlider> {
  final PageController _page = PageController();
  Timer? _timer;
  int _current = 0;

  int get _count => widget.promotions.isNotEmpty ? widget.promotions.length : 3;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_count > 1 && _page.hasClients) {
        _page.animateToPage((_current + 1) % _count, duration: const Duration(milliseconds: 450), curve: Curves.easeOut);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _page.dispose();
    super.dispose();
  }

  Widget _promotion(Json p) {
    final String url = '${p['target_url'] ?? ''}';
    return InkWell(
      onTap: url.startsWith('https://') ? () => openExternal(context, Uri.parse(url)) : null,
      child: Image.network(
        ApiClient.instance.uri('${p['image_url']}').toString(),
        fit: BoxFit.cover,
        semanticLabel: text(p['title']),
        errorBuilder: (_, _, _) => _banner(
          colors: const <Color>[kBrand, kBrandDark],
          icon: Icons.local_offer_outlined,
          tag: 'OFFER',
          title: text(p['title']),
          subtitle: 'Tap to see the offer.',
          action: url.startsWith('https://') ? 'View offer' : null,
          onTap: url.startsWith('https://') ? () => openExternal(context, Uri.parse(url)) : null,
        ),
      ),
    );
  }

  Widget _banner({
    required List<Color> colors,
    required IconData icon,
    required String tag,
    required String title,
    required String subtitle,
    String? action,
    VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: colors, begin: Alignment.topLeft, end: Alignment.bottomRight),
        ),
        child: Stack(
          children: <Widget>[
            Positioned(right: -18, bottom: -22, child: Icon(icon, size: 150, color: Colors.white.withValues(alpha: 0.16))),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 96, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.22), borderRadius: BorderRadius.circular(8)),
                    child: Text(
                      tag,
                      style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 1),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800, height: 1.15),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                  ),
                  if (action != null) ...<Widget>[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
                      child: Text(
                        action,
                        style: TextStyle(color: colors.last, fontSize: 12, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _defaults() => <Widget>[
    _banner(
      colors: const <Color>[kBrand, kBrandDark],
      icon: Icons.local_shipping,
      tag: 'JMR RENEWALS',
      title: 'Never miss a renewal again',
      subtitle: 'Insurance, fitness, PUC, tax and permits handled by our team.',
      action: 'Renew now',
      onTap: widget.onOpenVehicles,
    ),
    _banner(
      colors: const <Color>[Color(0xFF175CD3), Color(0xFF0B2E6B)],
      icon: Icons.receipt_long,
      tag: 'E-CHALLAN',
      title: 'Check pending traffic fines',
      subtitle: 'See challans on your vehicles in seconds.',
      action: 'Check fines',
      onTap: widget.onOpenChallans,
    ),
    _banner(
      colors: const <Color>[Color(0xFF079455), Color(0xFF054F31)],
      icon: Icons.directions_car,
      tag: 'MY GARAGE',
      title: 'Add all your vehicles',
      subtitle: 'Get reminders before any document expires.',
      action: 'Add vehicle',
      onTap: widget.onAddVehicle,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final List<Widget> slides = widget.promotions.isNotEmpty ? widget.promotions.map(_promotion).toList() : _defaults();
    return Column(
      children: <Widget>[
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: AspectRatio(
            aspectRatio: 16 / 7,
            child: PageView(controller: _page, onPageChanged: (int i) => setState(() => _current = i), children: slides),
          ),
        ),
        if (slides.length > 1)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                for (int i = 0; i < slides.length; i++)
                  GestureDetector(
                    onTap: () => _page.animateToPage(i, duration: const Duration(milliseconds: 300), curve: Curves.easeOut),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 250),
                      width: i == _current ? 18 : 6,
                      height: 6,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(color: i == _current ? kBrand : const Color(0xFFD0D5DD), borderRadius: BorderRadius.circular(3)),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Profile tab: who you are, and links to vehicles, payments, documents, settings, help and sign-out.
class ProfileHub extends StatelessWidget {
  const ProfileHub({
    super.key,
    required this.reloadKey,
    required this.onOpenVehicles,
    required this.onOpenPayments,
    required this.onOpenNotifications,
    required this.onChanged,
  });
  final Object reloadKey;
  final VoidCallback onOpenVehicles;
  final VoidCallback onOpenPayments;
  final VoidCallback onOpenNotifications;
  final VoidCallback onChanged;

  static String _initials(String name) {
    final List<String> parts = name.trim().split(RegExp(r'\s+')).where((String s) => s.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    return (parts.first[0] + (parts.length > 1 ? parts.last[0] : '')).toUpperCase();
  }

  Widget _item(IconData icon, String label, {String? trailing, VoidCallback? onTap, Color? color}) => ListTile(
    leading: Icon(icon, color: color ?? kBrand),
    title: Text(
      label,
      style: TextStyle(fontWeight: FontWeight.w600, color: color),
    ),
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (trailing != null) Text(trailing, style: const TextStyle(color: kMuted)),
        const Icon(Icons.chevron_right, color: kMuted),
      ],
    ),
    onTap: onTap,
  );

  @override
  Widget build(BuildContext context) {
    return Loader<(Json, Json)>(
      reloadKey: reloadKey,
      load: () async => (asMap((await ApiClient.instance.getMap('/api/profile'))['profile']), await ApiClient.instance.getMap('/api/customer/overview')),
      builder: (BuildContext context, (Json, Json) data, Future<void> Function() reload) {
        final Json p = data.$1, o = data.$2;
        final String name = '${p['full_name'] ?? ''}';
        return PageBody(
          maxWidth: 620,
          children: <Widget>[
            SoftCard(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: <Widget>[
                  CircleAvatar(
                    radius: 32,
                    backgroundColor: kBrand,
                    child: Text(
                      _initials(name),
                      style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(text(name), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                        Text(text(p['email']), style: const TextStyle(color: kMuted)),
                        if ('${p['phone'] ?? ''}'.isNotEmpty) Text('${p['phone']}', style: const TextStyle(color: kMuted)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            SoftCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: <Widget>[
                  _item(Icons.directions_car_outlined, 'My vehicles', trailing: '${o['vehicles'] ?? 0} vehicles', onTap: onOpenVehicles),
                  _item(
                    Icons.badge_outlined,
                    'My driving licence',
                    trailing: 'Photo, signature, card',
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const MyLicenceScreen())),
                  ),
                  _item(Icons.account_balance_wallet_outlined, 'Dues & payments', trailing: formatMoney(o['total_paid']), onTap: onOpenPayments),
                  _item(
                    Icons.folder_outlined,
                    'Documents',
                    trailing: 'View & download',
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const DocumentsScreen())),
                  ),
                  _item(Icons.notifications_outlined, 'Notifications', onTap: onOpenNotifications),
                  _item(
                    Icons.settings_outlined,
                    'Settings',
                    onTap: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => Scaffold(appBar: redAppBar('Settings'), body: const ProfilePage()),
                        ),
                      );
                      onChanged();
                    },
                  ),
                  _item(
                    Icons.help_outline,
                    'Help & support',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => Scaffold(appBar: redAppBar('Help & support'), body: const ContactPage()),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            SoftCard(
              padding: EdgeInsets.zero,
              child: _item(
                Icons.logout,
                'Logout',
                color: const Color(0xFFB42318),
                onTap: () async {
                  if (await confirm(context, 'Log out?', 'You will need to sign in again to see your vehicles.', action: 'Logout', destructive: true)) {
                    await AppSession.instance.logout();
                  }
                },
              ),
            ),
          ],
        );
      },
    );
  }
}
