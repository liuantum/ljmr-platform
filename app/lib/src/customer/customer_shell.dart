import 'dart:async';

import 'package:material_ui/material_ui.dart' hide Text;

import '../core/ads.dart';
import '../core/api.dart';
import '../core/downloads.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/reminders.dart';
import '../core/session.dart';
import '../core/support_contacts.dart';
import '../core/widgets.dart';
import 'challans_page.dart';
import 'checkout.dart';
import 'documents_page.dart';
import 'get_rc_page.dart';
import 'licence_page.dart';
import 'notifications_page.dart';
import 'premium_dashboard.dart';
import 'profile_page.dart';
import 'reminder_banner.dart';
import 'ui.dart';
import 'vehicle_uploads.dart';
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
    ('Payments', Icons.payments_outlined, Icons.payments),
    ('Profile', Icons.person_outline, Icons.person),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshUnread();
    SupportContacts.instance.refresh();
    // Expiry reminders are scheduled on the phone from the customer's vehicle dates, and kept fresh in the background.
    LocalReminders.instance.sync();
    LocalReminders.instance.startBackgroundRefresh();
    AppLanguage.code.addListener(_languageChanged);
    AppLanguage.load();
  }

  void _languageChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    AppLanguage.code.removeListener(_languageChanged);
    // Sign-in screens and other portals are English.
    AppLanguage.reset();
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
                  .map(((String, IconData, IconData) t) => NavigationDestination(icon: Icon(t.$2), selectedIcon: Icon(t.$3), label: tr(t.$1)))
                  .toList(),
            ),
    );
  }
}

/// Home: document status, services, offers, upcoming renewals, wallet and support.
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

  void _push(BuildContext context, Widget screen) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen)).then((_) => onChanged());

  @override
  Widget build(BuildContext context) {
    return Loader<(Json, List<Json>, List<Json>, Json, List<Json>)>(
      reloadKey: reloadKey,
      load: () async => (
        await ApiClient.instance.getMap('/api/customer/overview'),
        await loadMyVehicles(),
        await ApiClient.instance.items('/api/public/promotions').catchError((Object _) => <Json>[]),
        await ApiClient.instance.getMap('/api/customer/wallet').catchError((Object _) => <String, dynamic>{}),
        await loadCBooks().catchError((Object _) => <Json>[]),
      ),
      builder: (BuildContext context, (Json, List<Json>, List<Json>, Json, List<Json>) data, Future<void> Function() reload) {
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
        final int expired = due.where(((Json, String, String, int) d) => d.$4 < 0).length;
        final int expiringSoon = due.where(((Json, String, String, int) d) => d.$4 >= 0 && d.$4 <= 30).length;
        return PageBody(
          maxWidth: 900,
          children: <Widget>[
            ComplianceHero(
              vehicles: vehicles.length,
              expired: expired,
              expiringSoon: expiringSoon,
              openChallans: int.tryParse('${o['open_challans']}') ?? 0,
              onOpenVehicles: onOpenVehicles,
              onOpenChallans: onOpenChallans,
              onAddVehicle: () => _addVehicle(context),
            ),
            WalletCard(balance: num.tryParse('${data.$4['balance']}') ?? 0, onOpen: () => _push(context, const WalletScreen())),
            const SectionTitle('Services'),
            ServicesGrid(
              services: <HomeService>[
                HomeService('Add vehicle', Icons.add_circle_outline, kBrand, () => _addVehicle(context)),
                HomeService('RC card', Icons.credit_card, const Color(0xFF444CE7), () => _push(context, const GetRcScreen())),
                HomeService('Licence card', Icons.badge_outlined, const Color(0xFF0E9384), () => _push(context, const MyLicenceScreen())),
                HomeService('Documents', Icons.folder_copy_outlined, const Color(0xFF7A5AF8), () => _push(context, const DocumentsScreen())),
                HomeService('Price list', Icons.sell_outlined, const Color(0xFFDC6803), () => _push(context, const PriceListScreen())),
                HomeService('Invite friends', Icons.share_outlined, const Color(0xFF128C4A), () => SupportContacts.instance.invite(context)),
              ],
            ),
            if (data.$5.isNotEmpty) ...<Widget>[
              const SectionTitle('C-book'),
              CBookHomeCard(items: data.$5, onOpen: () => _push(context, const CBookScreen())),
            ],
            const SizedBox(height: 4),
            // Only the admin's live promotions; nothing shows when there are none (no repeat of Home features).
            if (data.$3.isNotEmpty) ...<Widget>[_AdSlider(promotions: data.$3), const SizedBox(height: 4)],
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
              for (final (Json, String, String, int) d in due.take(4))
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
            const SizedBox(height: 4),
            const SupportCard(),
          ],
        );
      },
    );
  }
}

/// Offers slider on Home: the admin's live Promotions. Swipes by itself every 5 seconds and can be swiped by hand.
class _AdSlider extends StatefulWidget {
  const _AdSlider({required this.promotions});
  final List<Json> promotions;

  @override
  State<_AdSlider> createState() => _AdSliderState();
}

class _AdSliderState extends State<_AdSlider> {
  final PageController _page = PageController();
  Timer? _timer;
  int _current = 0;

  int get _count => widget.promotions.length;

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

  @override
  Widget build(BuildContext context) {
    final List<Widget> slides = widget.promotions.map(_promotion).toList();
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

/// Profile tab: who you are, settings, policies and sign-out. Other features live on Home and the bottom bar.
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

  /// English or Telugu for the whole customer app. Applies at once and is remembered on this device.
  static Future<void> _chooseLanguage(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (BuildContext sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Align(alignment: Alignment.centerLeft, child: Text('Language', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
            ),
            for (final (String, String) l in <(String, String)>[('en', 'English'), ('te', 'తెలుగు (Telugu)')])
              ListTile(
                leading: Icon(AppLanguage.code.value == l.$1 ? Icons.radio_button_checked : Icons.radio_button_off, color: kBrand),
                title: Text(l.$2, style: const TextStyle(fontWeight: FontWeight.w600)),
                onTap: () {
                  AppLanguage.set(l.$1);
                  Navigator.of(sheet).pop();
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Loader<Json>(
      reloadKey: reloadKey,
      load: () async => asMap((await ApiClient.instance.getMap('/api/profile'))['profile']),
      builder: (BuildContext context, Json p, Future<void> Function() reload) {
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
                  ValueListenableBuilder<String>(
                    valueListenable: AppLanguage.code,
                    builder: (BuildContext context, String code, Widget? _) => _item(
                      Icons.translate,
                      'Language',
                      trailing: code == 'te' ? 'తెలుగు' : 'English',
                      onTap: () => _chooseLanguage(context),
                    ),
                  ),
                  _item(
                    Icons.policy_outlined,
                    'Terms & policies',
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PoliciesScreen())),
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
