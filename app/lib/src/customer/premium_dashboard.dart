import 'package:material_ui/material_ui.dart' hide Text;

import '../core/api.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/support_contacts.dart';
import '../core/widgets.dart';
import '../public/public_shell.dart' show ContactPage;
import 'ui.dart';

// Building blocks of the customer Home screen. Everything here opens a feature the customer really has:
// vehicles & renewals, e-Challan check, RC and licence cards, documents, the JMR Wallet, payments and support.

/// Top card on Home: how the customer's documents stand right now, with three key numbers.
class ComplianceHero extends StatelessWidget {
  const ComplianceHero({
    super.key,
    required this.vehicles,
    required this.expired,
    required this.expiringSoon,
    required this.openChallans,
    required this.onOpenVehicles,
    required this.onOpenChallans,
    required this.onAddVehicle,
  });
  final int vehicles;
  final int expired;
  final int expiringSoon;
  final int openChallans;
  final VoidCallback onOpenVehicles;
  final VoidCallback onOpenChallans;
  final VoidCallback onAddVehicle;

  @override
  Widget build(BuildContext context) {
    final bool none = vehicles == 0;
    final int attention = expired + expiringSoon;
    final (IconData, String, String) status = none
        ? (Icons.directions_car_outlined, 'Add your first vehicle', 'We track insurance, fitness, PUC, tax and permits, and remind you before they expire.')
        : expired > 0
        ? (Icons.error_outline, '$expired document${expired == 1 ? '' : 's'} expired', 'Renew now to stay road-legal and avoid fines.')
        : attention > 0
        ? (Icons.schedule, '$attention document${attention == 1 ? '' : 's'} due soon', 'Due in the next 30 days. Renew early with JMR.')
        : (Icons.verified_outlined, 'All documents are up to date', 'Reminders are on. We will alert you before anything expires.');

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: const LinearGradient(colors: <Color>[Color(0xFFE5392B), kBrandDark], begin: Alignment.topLeft, end: Alignment.bottomRight),
        boxShadow: <BoxShadow>[BoxShadow(color: kBrand.withValues(alpha: 0.25), blurRadius: 18, offset: const Offset(0, 8))],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: <Widget>[
          Positioned(right: -30, top: -30, child: _ring(140)),
          Positioned(right: 40, bottom: -50, child: _ring(110)),
          Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(14)),
                      child: Icon(status.$1, color: Colors.white),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(status.$2, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800, height: 1.2)),
                          const SizedBox(height: 4),
                          Text(status.$3, style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 13, height: 1.35)),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (none)
                  FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: kBrand),
                    onPressed: onAddVehicle,
                    icon: const Icon(Icons.add),
                    label: const Text('Add vehicle', style: TextStyle(fontWeight: FontWeight.w800)),
                  )
                else
                  Row(
                    children: <Widget>[
                      _HeroMetric(value: '$vehicles', label: vehicles == 1 ? 'Vehicle' : 'Vehicles', onTap: onOpenVehicles),
                      const SizedBox(width: 10),
                      _HeroMetric(value: '$attention', label: 'Need renewal', onTap: onOpenVehicles, alert: attention > 0),
                      const SizedBox(width: 10),
                      _HeroMetric(value: '$openChallans', label: 'Open challans', onTap: onOpenChallans, alert: openChallans > 0),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static Widget _ring(double size) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white.withValues(alpha: 0.10), width: 18)),
  );
}

class _HeroMetric extends StatelessWidget {
  const _HeroMetric({required this.value, required this.label, required this.onTap, this.alert = false});
  final String value;
  final String label;
  final VoidCallback onTap;
  final bool alert;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Material(
        color: Colors.white.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Text(value, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
                    if (alert) ...<Widget>[
                      const SizedBox(width: 6),
                      Container(width: 7, height: 7, decoration: const BoxDecoration(color: Color(0xFFFEC84B), shape: BoxShape.circle)),
                    ],
                  ],
                ),
                Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 12)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One service on the Home grid.
class HomeService {
  const HomeService(this.label, this.icon, this.color, this.onTap);
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
}

/// "Services" grid: three per row on phones, six in one row on wide screens.
class ServicesGrid extends StatelessWidget {
  const ServicesGrid({super.key, required this.services});
  final List<HomeService> services;

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      padding: const EdgeInsets.fromLTRB(8, 14, 8, 6),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints c) {
          final int columns = c.maxWidth >= 640 ? 6 : 3;
          final double w = (c.maxWidth / columns).floorToDouble();
          return Wrap(
            children: <Widget>[
              for (final HomeService s in services)
                SizedBox(width: w, child: _ServiceTile(service: s)),
            ],
          );
        },
      ),
    );
  }
}

class _ServiceTile extends StatelessWidget {
  const _ServiceTile({required this.service});
  final HomeService service;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: service.label,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: service.onTap,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 10, top: 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(color: service.color.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(16)),
                child: Icon(service.icon, color: service.color, size: 26),
              ),
              const SizedBox(height: 7),
              Text(
                service.label,
                textAlign: TextAlign.center,
                maxLines: 2,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, height: 1.2, color: Color(0xFF344054)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The JMR Wallet: a prepaid balance that pays for RC/licence card downloads and registration fees in one tap.
class WalletCard extends StatelessWidget {
  const WalletCard({super.key, required this.balance, required this.onOpen});
  final num balance;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      onTap: onOpen,
      padding: const EdgeInsets.all(16),
      child: Row(
        children: <Widget>[
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: <Color>[Color(0xFF12B76A), Color(0xFF067647)]),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(Icons.account_balance_wallet, color: Colors.white),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text('JMR Wallet', style: TextStyle(fontSize: 13, color: kMuted, fontWeight: FontWeight.w600)),
                Text(formatMoney(balance), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                const Text('Pay for RC & licence cards and registration in one tap.', style: TextStyle(fontSize: 12, color: kMuted)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF079455), padding: const EdgeInsets.symmetric(horizontal: 16)),
            onPressed: onOpen,
            child: const Text('Add money'),
          ),
        ],
      ),
    );
  }
}

/// "Need help?" card: call, WhatsApp chat and the WhatsApp group, as the admin set them.
class SupportCard extends StatelessWidget {
  const SupportCard({super.key});

  @override
  Widget build(BuildContext context) {
    final SupportContacts s = SupportContacts.instance;
    return ValueListenableBuilder<Json>(
      valueListenable: s.data,
      builder: (BuildContext context, Json _, Widget? _) {
        return SoftCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const CircleAvatar(radius: 22, backgroundColor: Color(0xFFFEE4E2), child: Icon(Icons.support_agent, color: kBrand)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const Text('Need help?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                        Text(
                          s.hours.isNotEmpty ? 'JMR team · ${s.hours}' : 'Talk to the JMR team about renewals and documents.',
                          style: const TextStyle(color: kMuted, fontSize: 12.5),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: <Widget>[
                  if (s.phone.isNotEmpty) Expanded(child: _ContactButton(icon: Icons.call, label: 'Call', color: kBrand, onTap: () => s.call(context))),
                  if (s.phone.isNotEmpty && s.whatsappNumber.isNotEmpty) const SizedBox(width: 10),
                  if (s.whatsappNumber.isNotEmpty)
                    Expanded(child: _ContactButton(icon: Icons.chat, label: 'WhatsApp', color: const Color(0xFF128C4A), onTap: () => s.chat(context))),
                  if (s.phone.isEmpty && s.whatsappNumber.isEmpty)
                    Expanded(
                      child: _ContactButton(icon: Icons.mail_outline, label: 'Send us a message', color: kBrand, onTap: () => openSupport(context)),
                    ),
                ],
              ),
              if (s.groupUrl.isNotEmpty) ...<Widget>[
                const SizedBox(height: 12),
                Material(
                  color: const Color(0xFFECFDF3),
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => s.openGroup(context),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                      child: Row(
                        children: <Widget>[
                          Icon(Icons.groups, color: Color(0xFF128C4A)),
                          SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Join the JMR WhatsApp group for updates and offers',
                              style: TextStyle(color: Color(0xFF05603A), fontWeight: FontWeight.w700, fontSize: 13),
                            ),
                          ),
                          Icon(Icons.chevron_right, color: Color(0xFF128C4A)),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
              TextButton(onPressed: () => openSupport(context), child: const Text('All contact options')),
            ],
          ),
        );
      },
    );
  }
}

class _ContactButton extends StatelessWidget {
  const _ContactButton({required this.icon, required this.label, required this.color, required this.onTap});
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    style: OutlinedButton.styleFrom(
      foregroundColor: color,
      side: BorderSide(color: color.withValues(alpha: 0.35)),
      padding: const EdgeInsets.symmetric(vertical: 13),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    onPressed: onTap,
    icon: Icon(icon, size: 19),
    label: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
  );
}

/// Opens the full Help & support screen.
void openSupport(BuildContext context) {
  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const CustomerSupportScreen()));
}

/// Help & support: every contact option the admin set, then the message form.
class CustomerSupportScreen extends StatefulWidget {
  const CustomerSupportScreen({super.key});

  @override
  State<CustomerSupportScreen> createState() => _CustomerSupportScreenState();
}

class _CustomerSupportScreenState extends State<CustomerSupportScreen> {
  @override
  void initState() {
    super.initState();
    SupportContacts.instance.refresh();
  }

  Widget _tile(IconData icon, Color color, String title, String subtitle, VoidCallback onTap) => SoftCard(
    margin: const EdgeInsets.only(bottom: 10),
    onTap: onTap,
    child: Row(
      children: <Widget>[
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(color: color.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(12)),
          child: Icon(icon, color: color),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
              Text(subtitle, style: const TextStyle(color: kMuted, fontSize: 13)),
            ],
          ),
        ),
        const Icon(Icons.chevron_right, color: kMuted),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final SupportContacts s = SupportContacts.instance;
    return Scaffold(
      appBar: redAppBar('Help & support'),
      body: ValueListenableBuilder<Json>(
        valueListenable: s.data,
        builder: (BuildContext context, Json _, Widget? _) => PageBody(
          maxWidth: 620,
          children: <Widget>[
            if (s.hasAny) ...<Widget>[
              const SectionTitle('Contact JMR'),
              if (s.phone.isNotEmpty) _tile(Icons.call, kBrand, 'Call us', s.phone, () => s.call(context)),
              if (s.whatsappNumber.isNotEmpty) _tile(Icons.chat, const Color(0xFF128C4A), 'Chat on WhatsApp', s.whatsappNumber, () => s.chat(context)),
              if (s.groupUrl.isNotEmpty) _tile(Icons.groups, const Color(0xFF128C4A), 'WhatsApp group', 'Updates, offers and renewal news', () => s.openGroup(context)),
              if (s.channelUrl.isNotEmpty) _tile(Icons.campaign_outlined, const Color(0xFF128C4A), 'WhatsApp channel', 'Follow JMR announcements', () => s.openChannel(context)),
              if (s.email.isNotEmpty) _tile(Icons.mail_outline, const Color(0xFF175CD3), 'Email', s.email, () => s.mail(context)),
              if (s.hours.isNotEmpty || s.address.isNotEmpty)
                SoftCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      if (s.hours.isNotEmpty)
                        Row(children: <Widget>[const Icon(Icons.schedule, size: 18, color: kMuted), const SizedBox(width: 8), Expanded(child: Text(s.hours))]),
                      if (s.hours.isNotEmpty && s.address.isNotEmpty) const SizedBox(height: 8),
                      if (s.address.isNotEmpty)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[const Icon(Icons.location_on_outlined, size: 18, color: kMuted), const SizedBox(width: 8), Expanded(child: Text(s.address))],
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
            ],
            const ContactPage(embedded: true),
          ],
        ),
      ),
    );
  }
}

/// Price list: what each JMR service costs in the app, from the admin's fee settings.
class PriceListScreen extends StatelessWidget {
  const PriceListScreen({super.key});

  Widget _row(String label, num amount, {String? note}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Row(
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
              if (note != null) Text(note, style: const TextStyle(color: kMuted, fontSize: 12)),
            ],
          ),
        ),
        Text(amount <= 0 ? 'Free' : formatMoney(amount), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: redAppBar('Price list'),
      body: Loader<Json>(
        load: () => ApiClient.instance.getMap('/api/settings/payment-info'),
        builder: (BuildContext context, Json info, Future<void> Function() reload) {
          final Json renewals = asMap(info['renewal_fees']);
          final num registration = num.tryParse('${info['registration_fee']}') ?? 0;
          return PageBody(
            maxWidth: 620,
            children: <Widget>[
              const Notice('These are JMR\'s charges in the app. Traffic fines are paid on the government e-Challan site.', success: true),
              const SectionTitle('Document renewals'),
              SoftCard(
                child: Column(
                  children: <Widget>[
                    for (final MapEntry<String, dynamic> e in renewals.entries) ...<Widget>[
                      if (e.key != renewals.keys.first) const Divider(height: 1),
                      _row(e.key, num.tryParse('${e.value}') ?? 0),
                    ],
                    if (renewals.isEmpty) const Padding(padding: EdgeInsets.all(8), child: Text('No renewal charges set yet.', style: TextStyle(color: kMuted))),
                  ],
                ),
              ),
              const SectionTitle('Cards & registration'),
              SoftCard(
                child: Column(
                  children: <Widget>[
                    _row('RC card download', num.tryParse('${info['rc_download_fee']}') ?? 0, note: 'Per vehicle'),
                    const Divider(height: 1),
                    _row('Licence card download', num.tryParse('${info['dl_download_fee']}') ?? 0),
                    const Divider(height: 1),
                    _row('Vehicle registration with JMR', registration, note: 'Once per vehicle'),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Terms, privacy and refund policies the customer accepted at sign-up.
class PoliciesScreen extends StatelessWidget {
  const PoliciesScreen({super.key});

  static const List<(String, String)> _keys = <(String, String)>[
    ('terms_conditions', 'Terms and conditions'),
    ('privacy_policy', 'Privacy policy'),
    ('refund_policy', 'Refund and cancellation policy'),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: redAppBar('Terms & policies'),
      body: Loader<Json>(
        load: () => ApiClient.instance.getMap('/api/legal'),
        builder: (BuildContext context, Json legal, Future<void> Function() reload) => PageBody(
          maxWidth: 720,
          children: <Widget>[
            for (final (String, String) k in _keys)
              if ('${legal[k.$1] ?? ''}'.trim().isNotEmpty)
                SoftCard(
                  padding: EdgeInsets.zero,
                  child: ExpansionTile(
                    title: Text(k.$2, style: const TextStyle(fontWeight: FontWeight.w700)),
                    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    shape: const Border(),
                    children: <Widget>[SelectableText('${legal[k.$1]}', style: const TextStyle(height: 1.5))],
                  ),
                ),
          ],
        ),
      ),
    );
  }
}
