import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/brand.dart';
import '../core/format.dart';
import 'public_shell.dart';
import 'site_art.dart';
import 'site_style.dart';

/// The public website's pages, in menu order.
enum SitePage { home, services, approach, status, downloads, contact }

extension SitePageLabel on SitePage {
  String get label => switch (this) {
    SitePage.home => 'Home',
    SitePage.services => 'Services',
    SitePage.approach => 'Our approach',
    SitePage.status => 'Vehicle status',
    SitePage.downloads => 'RC & DL',
    SitePage.contact => 'Contact',
  };
}

typedef GoTo = void Function(SitePage page);

/// One service on the Home and Services pages.
class SiteService {
  const SiteService(this.tag, this.title, this.body, this.icon);
  final String tag;
  final String title;
  final String body;
  final IconData icon;
}

const List<SiteService> kSiteServices = <SiteService>[
  SiteService(
    'Coverage',
    'Insurance & renewals',
    'Keep policy details and important renewal dates easy to find. Ask our team when you need help understanding what comes next.',
    Icons.verified_user_outlined,
  ),
  SiteService(
    'Vehicle fitness',
    'Fitness certificates',
    'Keep fitness validity details visible and plan ahead for your next compliance step.',
    Icons.task_outlined,
  ),
  SiteService('Emissions', 'PUC certificates', 'See PUC dates alongside the rest of your vehicle file, so key renewals do not get lost.', Icons.schedule),
  SiteService(
    'Road tax & permits',
    'Tax and permits',
    'Road tax, permit and national permit dates kept in one place, with a reminder before each one is due.',
    Icons.route_outlined,
  ),
  SiteService('Licences', 'Driving licence dates', 'Track LMV, MCWG and transport licence validity next to the vehicles they drive.', Icons.badge_outlined),
  SiteService(
    'Reminders',
    'Alerts that reach you',
    'SMS, WhatsApp, email and phone reminders before anything expires, so nothing catches you out.',
    Icons.notifications_active_outlined,
  ),
];

// ------------------------------------------------------------------ Header

class SiteHeader extends StatelessWidget {
  const SiteHeader({super.key, required this.current, required this.goTo, required this.onSignIn, required this.onGetStarted});
  final SitePage current;
  final GoTo goTo;
  final VoidCallback onSignIn;
  final VoidCallback onGetStarted;

  @override
  Widget build(BuildContext context) {
    final bool wide = Site.wide(context);
    return Container(
      color: Site.paper,
      child: SafeArea(
        bottom: false,
        child: SiteFrame(
          child: SizedBox(
            height: wide ? 88 : 68,
            child: Row(
              children: <Widget>[
                MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    onTap: () => goTo(SitePage.home),
                    child: BrandLogo(height: wide ? 54 : 40, alignment: Alignment.centerLeft),
                  ),
                ),
                const Spacer(),
                if (wide) ...<Widget>[
                  for (final SitePage p in SitePage.values) _NavItem(p.label, active: p == current, onTap: () => goTo(p)),
                  const SizedBox(width: 12),
                  _NavItem('Sign in', bold: true, onTap: onSignIn),
                  const SizedBox(width: 20),
                  SiteButton('Get started', compact: true, onPressed: onGetStarted),
                ] else ...<Widget>[
                  TextButton(
                    onPressed: onSignIn,
                    child: Text(
                      'Sign in',
                      style: Site.text(14, weight: FontWeight.w600, color: Site.ink),
                    ),
                  ),
                  Builder(
                    builder: (BuildContext context) => IconButton(
                      tooltip: 'Menu',
                      onPressed: () => Scaffold.of(context).openEndDrawer(),
                      icon: const Icon(Icons.menu, color: Site.ink),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatefulWidget {
  const _NavItem(this.label, {required this.onTap, this.active = false, this.bold = false});
  final String label;
  final VoidCallback onTap;
  final bool active;
  final bool bold;

  @override
  State<_NavItem> createState() => _NavItemState();
}

class _NavItemState extends State<_NavItem> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final Color color = widget.active || widget.bold || _hover ? Site.ink : Site.body;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: IntrinsicWidth(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const SizedBox(height: 12),
                Text(
                  widget.label,
                  style: Site.text(14.5, weight: widget.bold ? FontWeight.w600 : (widget.active ? FontWeight.w500 : FontWeight.w400), color: color),
                ),
                const SizedBox(height: 10),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  height: 2,
                  color: widget.active ? Site.red : (_hover && !widget.bold ? Site.red.withValues(alpha: 0.3) : Colors.transparent),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Phone menu (end drawer).
class SiteDrawer extends StatelessWidget {
  const SiteDrawer({super.key, required this.current, required this.goTo, required this.onSignIn, required this.onGetStarted});
  final SitePage current;
  final GoTo goTo;
  final VoidCallback onSignIn;
  final VoidCallback onGetStarted;

  @override
  Widget build(BuildContext context) {
    void close(VoidCallback then) {
      Navigator.of(context).pop();
      then();
    }

    return Drawer(
      backgroundColor: Site.paper,
      shape: const RoundedRectangleBorder(),
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
          children: <Widget>[
            const Align(
              alignment: Alignment.centerLeft,
              child: BrandLogo(height: 44, alignment: Alignment.centerLeft),
            ),
            const SizedBox(height: 28),
            for (final SitePage p in SitePage.values)
              InkWell(
                onTap: () => close(() => goTo(p)),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  decoration: const BoxDecoration(
                    border: Border(bottom: BorderSide(color: Site.line)),
                  ),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          p.label,
                          style: Site.text(18, weight: p == current ? FontWeight.w600 : FontWeight.w400, color: p == current ? Site.red : Site.ink),
                        ),
                      ),
                      const Icon(Icons.arrow_forward, size: 18, color: Site.soft),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 28),
            SiteButton('Get started', onPressed: () => close(onGetStarted)),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: () => close(onSignIn),
              style: OutlinedButton.styleFrom(
                foregroundColor: Site.ink,
                side: const BorderSide(color: Site.line),
                padding: const EdgeInsets.symmetric(vertical: 18),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
              ),
              child: Text(
                'Sign in',
                style: Site.text(15, weight: FontWeight.w600, color: Site.ink),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ Shared blocks

/// A scrolling page: sections, then the call-to-action band and footer.
class SitePageScroll extends StatelessWidget {
  const SitePageScroll({super.key, required this.children, required this.goTo, required this.onGetStarted, this.cta = true});
  final List<Widget> children;
  final GoTo goTo;
  final VoidCallback onGetStarted;
  final bool cta;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          ...children,
          if (cta) _CtaBand(onGetStarted: onGetStarted, goTo: goTo),
          SiteFooter(goTo: goTo),
        ],
      ),
    );
  }
}

/// Framed illustration with a soft shadow, plus optional overlays.
class SceneCard extends StatelessWidget {
  const SceneCard({super.key, required this.aspect, required this.child, this.overlays = const <Widget>[]});
  final double aspect;
  final Widget child;
  final List<Widget> overlays;

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: aspect,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(2),
          boxShadow: <BoxShadow>[BoxShadow(color: const Color(0xFF6B4A3A).withValues(alpha: 0.16), blurRadius: 48, offset: const Offset(0, 24))],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: Stack(
            children: <Widget>[
              Positioned.fill(child: child),
              ...overlays,
            ],
          ),
        ),
      ),
    );
  }
}

/// Band at the top of inner pages: eyebrow, two-tone headline, intro, breadcrumb, optional illustration.
class PageHero extends StatelessWidget {
  const PageHero({
    super.key,
    required this.eyebrow,
    required this.first,
    required this.second,
    required this.intro,
    required this.crumb,
    required this.goTo,
    this.art,
  });
  final String eyebrow;
  final String first;
  final String second;
  final String intro;
  final String crumb;
  final GoTo goTo;
  final Widget? art;

  @override
  Widget build(BuildContext context) {
    final bool wide = Site.wide(context);
    final Widget text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Eyebrow(eyebrow, dot: true),
        const SizedBox(height: 22),
        Site.headline(first, second, size: wide ? 62 : 38),
        const SizedBox(height: 24),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 500),
          child: Text(intro, style: Site.text(wide ? 15.5 : 15, color: Site.body, height: 1.7)),
        ),
        const SizedBox(height: 28),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                onTap: () => goTo(SitePage.home),
                child: Text(
                  'HOME',
                  style: Site.text(10.5, weight: FontWeight.w500, color: Site.soft, spacing: 1.6),
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: Icon(Icons.arrow_forward, size: 14, color: Site.soft),
            ),
            Flexible(
              child: Text(
                crumb.toUpperCase(),
                style: Site.text(10.5, weight: FontWeight.w600, color: Site.ink, spacing: 1.6),
              ),
            ),
          ],
        ),
      ],
    );
    return Container(
      color: Site.band,
      child: SiteFrame(
        maxWidth: Site.heroWidth,
        vertical: wide ? 84 : 40,
        child: art == null
            ? text
            : wide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  Expanded(flex: 12, child: text),
                  const SizedBox(width: 56),
                  Expanded(flex: 10, child: art!),
                ],
              )
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: <Widget>[text, const SizedBox(height: 32), art!]),
      ),
    );
  }
}

/// Section heading: eyebrow, two-tone headline and, on wide screens, a paragraph on the right.
class SectionHead extends StatelessWidget {
  const SectionHead({super.key, required this.eyebrow, required this.first, required this.second, this.aside});
  final String eyebrow;
  final String first;
  final String second;
  final String? aside;

  @override
  Widget build(BuildContext context) {
    final bool wide = Site.wide(context);
    final Widget left = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Eyebrow(eyebrow),
        const SizedBox(height: 20),
        Site.headline(first, second, size: wide ? 50 : 34),
      ],
    );
    final Widget? right = aside == null ? null : Text(aside!, style: Site.text(14.5, color: Site.body, height: 1.75));
    if (right == null) return left;
    return wide
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Expanded(flex: 13, child: left),
              const SizedBox(width: 48),
              Expanded(
                flex: 9,
                child: Padding(padding: const EdgeInsets.only(bottom: 4), child: right),
              ),
            ],
          )
        : Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[left, const SizedBox(height: 18), right]);
  }
}

/// Lays out cards in [columns] equal columns on wide screens and one column on phones.
class CardGrid extends StatelessWidget {
  const CardGrid({super.key, required this.columns, required this.children, this.gap = 20});
  final int columns;
  final List<Widget> children;
  final double gap;

  @override
  Widget build(BuildContext context) {
    final int cols = Site.wide(context) ? columns : (MediaQuery.sizeOf(context).width >= 600 && columns > 1 ? 2 : 1);
    final List<Widget> rows = <Widget>[];
    for (int i = 0; i < children.length; i += cols) {
      final List<Widget> cells = <Widget>[];
      for (int j = 0; j < cols; j++) {
        if (j > 0) cells.add(SizedBox(width: gap));
        cells.add(Expanded(child: i + j < children.length ? children[i + j] : const SizedBox.shrink()));
      }
      if (rows.isNotEmpty) rows.add(SizedBox(height: gap));
      rows.add(
        IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: cells),
        ),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows);
  }
}

class _ServiceCard extends StatelessWidget {
  const _ServiceCard({required this.service, required this.art, required this.onTap, this.link = 'Discover the service'});
  final SiteService service;
  final Widget art;
  final VoidCallback onTap;
  final String link;

  @override
  Widget build(BuildContext context) {
    return SiteCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          art,
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 30, 24, 30),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Eyebrow(service.tag),
                const SizedBox(height: 14),
                Text(
                  service.title,
                  style: Site.text(21, weight: FontWeight.w500, color: Site.ink, spacing: -0.3),
                ),
                const SizedBox(height: 12),
                Text(service.body, style: Site.text(13.5, color: Site.body, height: 1.65)),
                const SizedBox(height: 30),
                ArrowLink(link, onTap: onTap),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CtaBand extends StatelessWidget {
  const _CtaBand({required this.onGetStarted, required this.goTo});
  final VoidCallback onGetStarted;
  final GoTo goTo;

  @override
  Widget build(BuildContext context) {
    final bool wide = Site.wide(context);
    final Widget copy = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        const Eyebrow('Start today', color: Color(0xFFF6C9C1)),
        const SizedBox(height: 16),
        Text(
          'Keep every date in view.',
          style: Site.text(wide ? 42 : 30, weight: FontWeight.w500, color: Colors.white, height: 1.1, spacing: -1.4),
        ),
        const SizedBox(height: 12),
        Text(
          'Add your vehicle in minutes. JMR keeps the dates and reminds you before anything expires.',
          style: Site.text(15, color: Colors.white.withValues(alpha: 0.78), height: 1.6),
        ),
      ],
    );
    final Widget actions = Wrap(
      spacing: 24,
      runSpacing: 16,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        FilledButton(
          onPressed: onGetStarted,
          style: FilledButton.styleFrom(
            backgroundColor: Colors.white,
            foregroundColor: Site.redDeep,
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                'Create your account',
                style: Site.text(15, weight: FontWeight.w600, color: Site.redDeep),
              ),
              const SizedBox(width: 12),
              const Icon(Icons.arrow_forward, size: 18),
            ],
          ),
        ),
        ArrowLink('Talk to our team', color: Colors.white, onTap: () => goTo(SitePage.contact)),
      ],
    );
    return Container(
      decoration: const BoxDecoration(gradient: LinearGradient(colors: <Color>[Site.redDeep, Color(0xFFB0291F)])),
      child: SiteFrame(
        vertical: wide ? 72 : 44,
        child: wide
            ? Row(
                children: <Widget>[
                  Expanded(child: copy),
                  const SizedBox(width: 48),
                  actions,
                ],
              )
            : Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[copy, const SizedBox(height: 28), actions]),
      ),
    );
  }
}

class SiteFooter extends StatelessWidget {
  const SiteFooter({super.key, required this.goTo});
  final GoTo goTo;

  @override
  Widget build(BuildContext context) {
    final bool wide = Site.wide(context);
    final Widget brand = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        const BrandLogo(height: 48, alignment: Alignment.centerLeft),
        const SizedBox(height: 18),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 340),
          child: Text(
            'Lalitha JMR Transport Services keeps your vehicle documents, dates and renewals in one calm, clear place.',
            style: Site.text(13.5, color: Site.body, height: 1.7),
          ),
        ),
      ],
    );
    final Widget links = Wrap(
      spacing: 28,
      runSpacing: 14,
      children: <Widget>[
        for (final SitePage p in SitePage.values)
          MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: () => goTo(p),
              child: Text(
                p.label,
                style: Site.text(14, weight: FontWeight.w500, color: Site.ink),
              ),
            ),
          ),
      ],
    );
    return Container(
      color: Site.paper,
      child: SiteFrame(
        vertical: 56,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            wide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(child: brand),
                      links,
                    ],
                  )
                : Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[brand, const SizedBox(height: 28), links]),
            const SizedBox(height: 40),
            Container(height: 1, color: Site.line),
            const SizedBox(height: 20),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 16,
              runSpacing: 8,
              children: <Widget>[
                Text('© ${DateTime.now().year} Lalitha JMR Transport Services', style: Site.text(12.5, color: Site.soft)),
                Text(
                  'JMR  ·  RAJAHMUNDRY',
                  style: Site.text(11, weight: FontWeight.w500, color: Site.soft, spacing: 2),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ Home

class SiteHome extends StatelessWidget {
  const SiteHome({super.key, required this.goTo, required this.onGetStarted});
  final GoTo goTo;
  final VoidCallback onGetStarted;

  @override
  Widget build(BuildContext context) {
    final bool wide = Site.wide(context);
    return SitePageScroll(
      goTo: goTo,
      onGetStarted: onGetStarted,
      children: <Widget>[
        _HomeHero(goTo: goTo, onGetStarted: onGetStarted),
        const PromotionsStrip(),
        Container(
          color: Site.paper,
          child: SiteFrame(
            vertical: wide ? 96 : 56,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const SectionHead(
                  eyebrow: 'Built around your vehicle',
                  first: 'Good records make',
                  second: 'the road feel simpler.',
                  aside: 'Whether it’s one vehicle or a working fleet, keep the essentials in view and get support with the details that matter.',
                ),
                SizedBox(height: wide ? 44 : 32),
                CardGrid(
                  columns: 3,
                  children: <Widget>[
                    for (int i = 0; i < 3; i++)
                      _ServiceCard(
                        service: kSiteServices[i],
                        onTap: () => goTo(SitePage.services),
                        art: AspectRatio(
                          aspectRatio: 400 / 208,
                          child: VehicleFileArt(
                            number: i + 1,
                            icon: kSiteServices[i].icon,
                            tilt: <double>[-0.06, -0.05, -0.04][i],
                            accentCard: <Color>[Site.redDeep, const Color(0xFF9C3A30), const Color(0xFF6E2A25)][i],
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 36),
                Align(
                  alignment: Alignment.centerLeft,
                  child: ArrowLink('View all services', diagonal: false, underline: true, onTap: () => goTo(SitePage.services)),
                ),
              ],
            ),
          ),
        ),
        _ReviewsSection(),
      ],
    );
  }
}

class _HomeHero extends StatelessWidget {
  const _HomeHero({required this.goTo, required this.onGetStarted});
  final GoTo goTo;
  final VoidCallback onGetStarted;

  @override
  Widget build(BuildContext context) {
    final bool wide = Site.wide(context);
    final Widget copy = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        const Eyebrow('Vehicle compliance, made clear', dot: true),
        const SizedBox(height: 26),
        Site.headline('Every vehicle has a story.', 'Keep its next chapter ready.', size: wide ? 73 : 42),
        const SizedBox(height: 28),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Text(
            'One thoughtful place for your vehicle documents, important dates and the people who can help you move forward.',
            style: Site.text(wide ? 16.5 : 15.5, color: Site.body, height: 1.7),
          ),
        ),
        const SizedBox(height: 36),
        Wrap(
          spacing: 28,
          runSpacing: 18,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            SiteButton('Create your account', onPressed: onGetStarted),
            ArrowLink('Explore our services', onTap: () => goTo(SitePage.services)),
          ],
        ),
        const SizedBox(height: 44),
        Wrap(
          spacing: 16,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            _Trust(Icons.verified_user_outlined, 'Your records stay private'),
            Container(width: 1, height: 16, color: Site.line),
            _Trust(Icons.event_available_outlined, 'Dates at a glance'),
          ],
        ),
      ],
    );
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: <Color>[Site.heroTop, Color(0xFFF1EAE1), Site.heroBottom]),
      ),
      child: Stack(
        children: <Widget>[
          SiteFrame(
            maxWidth: Site.heroWidth,
            vertical: wide ? 80 : 36,
            child: wide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: <Widget>[
                      Expanded(flex: 47, child: copy),
                      const SizedBox(width: 40),
                      const Expanded(flex: 53, child: _HeroScene()),
                    ],
                  )
                : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: <Widget>[copy, const SizedBox(height: 36), const _HeroScene()]),
          ),
          if (wide)
            Positioned(
              right: 36,
              bottom: 22,
              child: Text(
                'JMR  ·  RAJAHMUNDRY',
                style: Site.text(10.5, weight: FontWeight.w500, color: Site.soft, spacing: 2.2),
              ),
            ),
        ],
      ),
    );
  }
}

class _Trust extends StatelessWidget {
  const _Trust(this.icon, this.label);
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: <Widget>[
      Icon(icon, size: 17, color: Site.body),
      const SizedBox(width: 8),
      Text(label, style: Site.text(12.5, color: Site.body)),
    ],
  );
}

/// Hero illustration with a rotating "next step" card (01 / 04).
class _HeroScene extends StatefulWidget {
  const _HeroScene();

  @override
  State<_HeroScene> createState() => _HeroSceneState();
}

class _HeroSceneState extends State<_HeroScene> {
  static const List<(String, String, String)> _slides = <(String, String, String)>[
    ('Your next step', 'Nothing important gets lost.', 'A clearer view of what’s ahead'),
    ('Dates at a glance', 'Insurance, fitness, PUC and tax together.', 'Every document in one file'),
    ('Reminders that reach you', 'Alerts before anything expires.', 'Fifteen days ahead, then daily'),
    ('Help when you need it', 'Our team handles the renewal.', 'Care in every detail'),
  ];
  int _i = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted) setState(() => _i = (_i + 1) % _slides.length);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final (String eyebrow, String title, String caption) = _slides[_i];
    final bool wide = Site.wide(context);
    return SceneCard(
      aspect: 716 / 540,
      overlays: <Widget>[
        Positioned(
          left: wide ? 28 : 16,
          top: wide ? 28 : 16,
          // On phones the card spans the illustration's width; on wide screens it sizes to its text.
          right: wide ? null : 16,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 400),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 440),
              key: ValueKey<int>(_i),
              padding: EdgeInsets.symmetric(horizontal: wide ? 18 : 14, vertical: wide ? 16 : 12),
              decoration: BoxDecoration(
                color: const Color(0xFFFBF9F6),
                borderRadius: BorderRadius.circular(3),
                boxShadow: <BoxShadow>[BoxShadow(color: Colors.black.withValues(alpha: 0.08), blurRadius: 20, offset: const Offset(0, 8))],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Container(
                    width: 32,
                    height: 32,
                    decoration: const BoxDecoration(color: Site.rose, shape: BoxShape.circle),
                    child: const Icon(Icons.check, size: 17, color: Site.red),
                  ),
                  const SizedBox(width: 14),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          eyebrow.toUpperCase(),
                          style: Site.text(8.5, weight: FontWeight.w500, color: Site.soft, spacing: 1.4),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Site.text(wide ? 13.5 : 12.5, weight: FontWeight.w500, color: Site.ink),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(width: wide ? 28 : 16),
                  const Icon(Icons.north_east, size: 16, color: Site.body),
                ],
              ),
            ),
          ),
        ),
        Positioned(
          left: 24,
          right: 24,
          bottom: 22,
          child: Row(
            children: <Widget>[
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 400),
                  child: Text(
                    caption.toUpperCase(),
                    key: ValueKey<int>(_i),
                    style: Site.text(9.5, weight: FontWeight.w500, color: Colors.white.withValues(alpha: 0.85), spacing: 2),
                  ),
                ),
              ),
              Text(
                '${(_i + 1).toString().padLeft(2, '0')} / ${_slides.length.toString().padLeft(2, '0')}',
                style: Site.text(9.5, weight: FontWeight.w500, color: Colors.white.withValues(alpha: 0.85), spacing: 1.6),
              ),
            ],
          ),
        ),
      ],
      child: const RoadScene(),
    );
  }
}

// ------------------------------------------------------------------ Services

class SiteServices extends StatelessWidget {
  const SiteServices({super.key, required this.goTo, required this.onGetStarted});
  final GoTo goTo;
  final VoidCallback onGetStarted;

  @override
  Widget build(BuildContext context) {
    final bool wide = Site.wide(context);
    const List<Alignment> glows = <Alignment>[
      Alignment(0.45, -0.35),
      Alignment(-0.4, 0.4),
      Alignment(0.2, 0.5),
      Alignment(-0.5, -0.3),
      Alignment(0.5, 0.2),
      Alignment(-0.2, -0.5),
    ];
    final Widget intro = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        const Eyebrow('Our services'),
        const SizedBox(height: 20),
        Site.headline('Keep the essentials', 'in good order.', size: wide ? 46 : 34),
        const SizedBox(height: 22),
        Text(
          'Use your secure vehicle workspace to organise records and upcoming dates. For individual RTO or renewal assistance, speak with our team about what is available for your vehicle.',
          style: Site.text(14.5, color: Site.body, height: 1.75),
        ),
        const SizedBox(height: 28),
        ArrowLink('Speak with our team', onTap: () => goTo(SitePage.contact)),
      ],
    );
    final Widget grid = CardGrid(
      columns: 2,
      children: <Widget>[
        for (int i = 0; i < kSiteServices.length; i++)
          _ServiceCard(
            service: kSiteServices[i],
            link: 'Ask about this',
            onTap: () => goTo(SitePage.contact),
            art: AspectRatio(
              aspectRatio: 372 / 168,
              child: ServiceTileArt(number: i + 1, icon: kSiteServices[i].icon, label: kSiteServices[i].tag, glow: glows[i]),
            ),
          ),
      ],
    );
    return SitePageScroll(
      goTo: goTo,
      onGetStarted: onGetStarted,
      children: <Widget>[
        PageHero(
          eyebrow: 'Support for the details',
          first: 'A little more clarity',
          second: 'for every kind of journey.',
          intro: 'Keep the important information close at hand, and find the right person when a vehicle document needs attention.',
          crumb: 'Support for the details',
          goTo: goTo,
          art: SceneCard(
            aspect: 598 / 330,
            overlays: <Widget>[
              Positioned(
                left: 48,
                top: 4,
                child: _Tag(eyebrow: 'The JMR approach', title: 'Care in every detail.'),
              ),
              Positioned(
                left: 16,
                bottom: 16,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  color: const Color(0xFFF7F3EE).withValues(alpha: 0.92),
                  child: Text(
                    'JMR  ·  CARE IN EVERY DETAIL',
                    style: Site.text(8.5, weight: FontWeight.w500, color: Site.body, spacing: 1.6),
                  ),
                ),
              ),
            ],
            child: const RoadScene(closeUp: true),
          ),
        ),
        Container(
          color: Site.paper,
          child: SiteFrame(
            vertical: wide ? 96 : 52,
            child: wide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(
                        flex: 9,
                        child: Padding(padding: const EdgeInsets.only(right: 56), child: intro),
                      ),
                      Expanded(flex: 16, child: grid),
                    ],
                  )
                : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: <Widget>[intro, const SizedBox(height: 32), grid]),
          ),
        ),
      ],
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.eyebrow, required this.title});
  final String eyebrow;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: const Color(0xFFFBF9F6),
        borderRadius: BorderRadius.circular(3),
        boxShadow: <BoxShadow>[BoxShadow(color: Colors.black.withValues(alpha: 0.07), blurRadius: 16, offset: const Offset(0, 6))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            eyebrow.toUpperCase(),
            style: Site.text(8, weight: FontWeight.w500, color: Site.soft, spacing: 1.4),
          ),
          const SizedBox(height: 6),
          Text(
            title,
            style: Site.text(13.5, weight: FontWeight.w600, color: Site.ink),
          ),
          const SizedBox(height: 8),
          Container(width: 60, height: 2, color: Site.red),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ Our approach

class SiteApproach extends StatelessWidget {
  const SiteApproach({super.key, required this.goTo, required this.onGetStarted});
  final GoTo goTo;
  final VoidCallback onGetStarted;

  static const List<(String, String, IconData)> _steps = <(String, String, IconData)>[
    ('Add your vehicle', 'Create a free account and add your registration number. It takes a couple of minutes.', Icons.directions_car_outlined),
    ('We check the details', 'JMR confirms your vehicle against official Vahan records, so every date starts out right.', Icons.fact_check_outlined),
    (
      'Reminders before anything expires',
      'You hear from us fifteen and ten days ahead, then every day from five days out.',
      Icons.notifications_active_outlined,
    ),
    ('Renew with our team', 'Request a renewal from the app and follow it to completion. The paperwork is ours to handle.', Icons.handshake_outlined),
  ];

  @override
  Widget build(BuildContext context) {
    final bool wide = Site.wide(context);
    return SitePageScroll(
      goTo: goTo,
      onGetStarted: onGetStarted,
      children: <Widget>[
        PageHero(
          eyebrow: 'Our approach',
          first: 'Calm, careful help',
          second: 'at every step.',
          intro: 'We keep the records tidy, the dates visible and the next step obvious, so looking after a vehicle feels less like paperwork.',
          crumb: 'Our approach',
          goTo: goTo,
          art: SceneCard(
            aspect: 598 / 330,
            overlays: <Widget>[
              Positioned(
                left: 20,
                top: 16,
                child: _Tag(eyebrow: 'How we work', title: 'Four simple steps.'),
              ),
            ],
            child: const RoadScene(),
          ),
        ),
        Container(
          color: Site.paper,
          child: SiteFrame(
            vertical: wide ? 96 : 52,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const SectionHead(
                  eyebrow: 'How it works',
                  first: 'From first record',
                  second: 'to finished renewal.',
                  aside: 'One workspace for your documents, and one team that knows them. Nothing is left to memory.',
                ),
                SizedBox(height: wide ? 44 : 32),
                CardGrid(
                  columns: 4,
                  children: <Widget>[
                    for (int i = 0; i < _steps.length; i++)
                      SiteCard(
                        padding: const EdgeInsets.fromLTRB(24, 26, 24, 30),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                NumberTag(i + 1),
                                const Spacer(),
                                Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(color: Site.rose.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(12)),
                                  child: Icon(_steps[i].$3, color: Site.red, size: 22),
                                ),
                              ],
                            ),
                            const SizedBox(height: 28),
                            Text(
                              _steps[i].$1,
                              style: Site.text(19, weight: FontWeight.w500, color: Site.ink, spacing: -0.3, height: 1.25),
                            ),
                            const SizedBox(height: 12),
                            Text(_steps[i].$2, style: Site.text(13.5, color: Site.body, height: 1.65)),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        _ReviewsSection(),
      ],
    );
  }
}

// ------------------------------------------------------------------ Vehicle status / Contact

class SiteStatus extends StatelessWidget {
  const SiteStatus({super.key, required this.goTo, required this.onGetStarted});
  final GoTo goTo;
  final VoidCallback onGetStarted;

  @override
  Widget build(BuildContext context) {
    return SitePageScroll(
      goTo: goTo,
      onGetStarted: onGetStarted,
      children: <Widget>[
        PageHero(
          eyebrow: 'Vehicle status',
          first: 'Check the dates',
          second: 'in a moment.',
          intro: 'Enter a registration number to see insurance, fitness, PUC, tax and permit validity for vehicles registered with JMR. Owner details are never shown.',
          crumb: 'Vehicle status',
          goTo: goTo,
        ),
        Container(
          color: Site.paper,
          child: SiteFrame(
            vertical: 56,
            child: Center(
              child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 720), child: const VehicleStatusPage(embedded: true)),
            ),
          ),
        ),
      ],
    );
  }
}

class SiteContact extends StatelessWidget {
  const SiteContact({super.key, required this.goTo, required this.onGetStarted});
  final GoTo goTo;
  final VoidCallback onGetStarted;

  @override
  Widget build(BuildContext context) {
    return SitePageScroll(
      goTo: goTo,
      onGetStarted: onGetStarted,
      cta: false,
      children: <Widget>[
        PageHero(
          eyebrow: 'Contact',
          first: 'Talk to someone',
          second: 'who knows the details.',
          intro: 'Questions about a renewal, a document or your account? Send us a message and the JMR team will get back to you.',
          crumb: 'Contact',
          goTo: goTo,
        ),
        Container(
          color: Site.paper,
          child: SiteFrame(
            vertical: 56,
            child: Center(
              child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 680), child: const ContactPage(embedded: true)),
            ),
          ),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ Reviews

class _ReviewsSection extends StatefulWidget {
  @override
  State<_ReviewsSection> createState() => _ReviewsSectionState();
}

class _ReviewsSectionState extends State<_ReviewsSection> {
  List<Json> _items = <Json>[];

  @override
  void initState() {
    super.initState();
    ApiClient.instance
        .items('/api/testimonials')
        .then((List<Json> items) {
          if (mounted) setState(() => _items = items.take(3).toList());
        })
        .catchError((Object _) {});
  }

  @override
  Widget build(BuildContext context) {
    final bool wide = Site.wide(context);
    return Container(
      color: Site.band,
      child: SiteFrame(
        vertical: wide ? 88 : 52,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const SectionHead(eyebrow: 'What customers say', first: 'Trusted by owners', second: 'across the region.'),
            const SizedBox(height: 36),
            if (_items.isEmpty)
              Text('No reviews yet. Be the first to share your experience.', style: Site.text(14.5, color: Site.body))
            else
              CardGrid(
                columns: 3,
                children: <Widget>[
                  for (final Json r in _items)
                    SiteCard(
                      padding: const EdgeInsets.all(26),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Row(
                            children: List<Widget>.generate(
                              5,
                              (int i) => Icon(i < (int.tryParse('${r['rating']}') ?? 0) ? Icons.star : Icons.star_border, size: 16, color: Site.red),
                            ),
                          ),
                          const SizedBox(height: 16),
                          Text('“${text(r['message'])}”', style: Site.text(15, color: Site.ink, height: 1.6)),
                          const SizedBox(height: 18),
                          Text(
                            text(r['name']),
                            style: Site.text(13.5, weight: FontWeight.w600, color: Site.ink),
                          ),
                          if ('${r['designation'] ?? ''}'.trim().isNotEmpty) Text(text(r['designation']), style: Site.text(12.5, color: Site.soft)),
                        ],
                      ),
                    ),
                ],
              ),
            const SizedBox(height: 28),
            Align(
              alignment: Alignment.centerLeft,
              child: ArrowLink('Write a review', onTap: () => showReviewDialog(context)),
            ),
          ],
        ),
      ),
    );
  }
}
