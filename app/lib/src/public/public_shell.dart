import 'package:material_ui/material_ui.dart' hide Text;

import '../auth/auth_screens.dart';
import '../core/ads.dart';
import '../core/api.dart';
import '../core/downloads.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/widgets.dart';
import 'public_downloads_page.dart';
import 'site_pages.dart';
import 'site_style.dart';

/// Public website for visitors who are not signed in: Home, Services, Our approach, Vehicle status and Contact.
/// The same pages show in the Android and iOS apps before sign-in. Design: lib/src/public/site_*.dart.
class PublicShell extends StatefulWidget {
  const PublicShell({super.key});

  @override
  State<PublicShell> createState() => _PublicShellState();
}

class _PublicShellState extends State<PublicShell> {
  SitePage _page = SitePage.home;

  @override
  void initState() {
    super.initState();
    // Web: the QR code on JMR PDFs opens /vehicle-status?vehicle=<number>.
    if (Uri.base.path.endsWith('/vehicle-status') || Uri.base.queryParameters.containsKey('vehicle')) _page = SitePage.status;
  }

  void _goTo(SitePage page) => setState(() => _page = page);
  void _openLogin() => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const LoginScreen()));
  void _openRegister() => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const RegisterScreen()));

  @override
  Widget build(BuildContext context) {
    final Widget page = switch (_page) {
      SitePage.home => SiteHome(goTo: _goTo, onGetStarted: _openRegister),
      SitePage.services => SiteServices(goTo: _goTo, onGetStarted: _openRegister),
      SitePage.approach => SiteApproach(goTo: _goTo, onGetStarted: _openRegister),
      SitePage.status => SiteStatus(goTo: _goTo, onGetStarted: _openRegister),
      SitePage.downloads => const SiteDocumentDownloads(),
      SitePage.contact => SiteContact(goTo: _goTo, onGetStarted: _openRegister),
    };
    final ThemeData theme = Theme.of(context);
    // The whole public site, forms included, uses DM Sans.
    return Theme(
      data: theme.copyWith(
        textTheme: theme.textTheme.apply(fontFamily: Site.font),
        primaryTextTheme: theme.primaryTextTheme.apply(fontFamily: Site.font),
      ),
      child: Scaffold(
        backgroundColor: Site.paper,
        endDrawer: Site.wide(context) ? null : SiteDrawer(current: _page, goTo: _goTo, onSignIn: _openLogin, onGetStarted: _openRegister),
        body: AdLayer(
          child: Column(
            children: <Widget>[
              SiteHeader(current: _page, goTo: _goTo, onSignIn: _openLogin, onGetStarted: _openRegister),
              Expanded(
                child: KeyedSubtree(key: ValueKey<SitePage>(_page), child: page),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Active banner ads set by the admin, shown on the Home page under the hero. Hidden when there are none.
class PromotionsStrip extends StatefulWidget {
  const PromotionsStrip({super.key});

  @override
  State<PromotionsStrip> createState() => _PromotionsStripState();
}

class _PromotionsStripState extends State<PromotionsStrip> {
  List<Json> _items = <Json>[];
  final String _visitor = DateTime.now().microsecondsSinceEpoch.toRadixString(36);

  @override
  void initState() {
    super.initState();
    ApiClient.instance
        .items('/api/public/promotions')
        .then((List<Json> items) {
          if (!mounted) return;
          setState(() => _items = items);
          for (final Json item in items) {
            ApiClient.instance
                .post('/api/public/promotions/${item['id']}/event', <String, dynamic>{'event': 'impression', 'visitor_token': _visitor})
                .catchError((Object _) => null);
          }
        })
        .catchError((Object _) {});
  }

  Future<void> _open(Json item) async {
    ApiClient.instance
        .post('/api/public/promotions/${item['id']}/event', <String, dynamic>{'event': 'click', 'visitor_token': _visitor})
        .catchError((Object _) => null);
    final String url = '${item['target_url'] ?? ''}'.trim();
    if (url.isEmpty) return;
    await openExternal(context, url.startsWith('/') ? ApiClient.instance.uri(url) : Uri.parse(url));
  }

  @override
  Widget build(BuildContext context) {
    if (_items.isEmpty) return const SizedBox.shrink();
    return Container(
      color: Site.paper,
      padding: const EdgeInsets.only(top: 56),
      child: SiteFrame(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Eyebrow('Offers'),
            const SizedBox(height: 18),
            SizedBox(
              height: Site.wide(context) ? 200 : 160,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _items.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (BuildContext context, int i) {
                  final Json item = _items[i];
                  return InkWell(
                    borderRadius: BorderRadius.circular(2),
                    onTap: () => _open(item),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: AspectRatio(
                        aspectRatio: 16 / 9,
                        child: Image.network(
                          ApiClient.instance.uri('${item['image_url']}').toString(),
                          fit: BoxFit.cover,
                          semanticLabel: text(item['title']),
                          errorBuilder: (_, _, _) => Container(color: const Color(0xFFEAECF0), alignment: Alignment.center, child: Text(text(item['title']))),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class VehicleStatusPage extends StatefulWidget {
  const VehicleStatusPage({super.key, this.embedded = false});

  /// Inside the website's own scrolling page (no scroll view of its own).
  final bool embedded;

  @override
  State<VehicleStatusPage> createState() => _VehicleStatusPageState();
}

class _VehicleStatusPageState extends State<VehicleStatusPage> {
  final TextEditingController _number = TextEditingController();
  Json? _vehicle;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final String? fromLink = Uri.base.queryParameters['vehicle'];
    if (fromLink != null && RegExp(r'^[A-Za-z0-9 -]{4,20}$').hasMatch(fromLink)) {
      _number.text = fromLink.toUpperCase();
      WidgetsBinding.instance.addPostFrameCallback((_) => _search());
    }
  }

  @override
  void dispose() {
    _number.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final String number = _number.text.trim().toUpperCase().replaceAll(RegExp(r'\s+'), '');
    if (!RegExp(r'^[A-Z0-9-]{4,20}$').hasMatch(number)) {
      setState(() => _error = 'Enter a vehicle registration number, for example AP39RF9599.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _vehicle = null;
    });
    try {
      final Json data = await ApiClient.instance.getMap('/api/public/vehicles/${Uri.encodeComponent(number)}');
      if (mounted) setState(() => _vehicle = asMap(data['vehicle']));
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final Json? v = _vehicle;
    final List<Widget> children = <Widget>[
      Panel(
        title: 'Check document dates',
        subtitle: 'For vehicles registered with JMR. Owner contact details are never shown.',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            TextField(
              controller: _number,
              textCapitalization: TextCapitalization.characters,
              decoration: inputStyle('Registration number'),
              onSubmitted: (_) => _search(),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(onPressed: _busy ? null : _search, icon: const Icon(Icons.search), label: Text(_busy ? 'Checking...' : 'Check status')),
          ],
        ),
      ),
      if (_error != null) Notice(_error!),
      if (v != null)
        Panel(
          title: text(v['vehicle_number']),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Wrap(
                children: <Widget>[
                  Field('Vehicle class', text(v['vehicle_class'])),
                  Field('Fuel', text(v['fuel_type'])),
                  Field('Registering authority', text(v['registering_authority'])),
                  Field('Registration date', formatDate(v['registration_date'])),
                  Field('RC status', text(v['vehicle_status'])),
                ],
              ),
              const Divider(),
              ValidityList(vehicle: v),
            ],
          ),
        ),
    ];
    return widget.embedded ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children) : PageBody(maxWidth: 680, children: children);
  }
}

class ReviewsPage extends StatefulWidget {
  const ReviewsPage({super.key});

  @override
  State<ReviewsPage> createState() => _ReviewsPageState();
}

class _ReviewsPageState extends State<ReviewsPage> {
  final int _reload = 0;

  Future<void> _write() async {
    final bool? sent = await showDialog<bool>(context: context, builder: (_) => const _ReviewDialog());
    if (sent == true && mounted) showMessage(context, 'Thank you. Your review will appear after it is approved.');
  }

  @override
  Widget build(BuildContext context) {
    return Loader<List<Json>>(
      reloadKey: _reload,
      load: () => ApiClient.instance.items('/api/testimonials'),
      builder: (BuildContext context, List<Json> items, Future<void> Function() reload) {
        return PageBody(
          maxWidth: 820,
          children: <Widget>[
            Panel(
              title: 'What customers say',
              actions: <Widget>[OutlinedButton.icon(onPressed: _write, icon: const Icon(Icons.rate_review_outlined), label: const Text('Write a review'))],
              child: items.isEmpty
                  ? const EmptyState('No reviews yet. Be the first to share your experience.', icon: Icons.star_outline)
                  : Column(
                      children: items.map((Json r) {
                        final int rating = (int.tryParse('${r['rating']}') ?? 0).clamp(0, 5);
                        final String role = <String>['${r['designation'] ?? ''}', '${r['company'] ?? ''}'].where((String s) => s.trim().isNotEmpty).join(', ');
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: CircleAvatar(child: Text(text(r['name']).substring(0, 1).toUpperCase())),
                          title: Text(text(r['name']), style: const TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              if (role.isNotEmpty) Text(role, style: const TextStyle(fontSize: 12)),
                              Row(
                                children: List<Widget>.generate(
                                  5,
                                  (int i) => Icon(i < rating ? Icons.star : Icons.star_border, size: 16, color: const Color(0xFFF59E0B)),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(text(r['message'])),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
            ),
          ],
        );
      },
    );
  }
}

/// Opens the "Write a review" form; thanks the visitor when it is sent.
Future<void> showReviewDialog(BuildContext context) async {
  final bool? sent = await showDialog<bool>(context: context, builder: (_) => const _ReviewDialog());
  if (sent == true && context.mounted) showMessage(context, 'Thank you. Your review will appear after it is approved.');
}

class _ReviewDialog extends StatefulWidget {
  const _ReviewDialog();

  @override
  State<_ReviewDialog> createState() => _ReviewDialogState();
}

class _ReviewDialogState extends State<_ReviewDialog> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _designation = TextEditingController();
  final TextEditingController _message = TextEditingController();
  int _rating = 5;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _designation.dispose();
    _message.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ApiClient.instance.post('/api/testimonials', <String, dynamic>{
        'name': _name.text.trim(),
        'designation': _designation.text.trim(),
        'rating': _rating,
        'message': _message.text.trim(),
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
      title: const Text('Write a review'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (_error != null) Notice(_error!),
              TextField(controller: _name, decoration: inputStyle('Your name')),
              const SizedBox(height: 12),
              TextField(controller: _designation, decoration: inputStyle('Occupation or business (optional)')),
              const SizedBox(height: 12),
              Row(
                children: List<Widget>.generate(
                  5,
                  (int i) => IconButton(
                    tooltip: '${i + 1} star${i == 0 ? '' : 's'}',
                    onPressed: () => setState(() => _rating = i + 1),
                    icon: Icon(i < _rating ? Icons.star : Icons.star_border, color: const Color(0xFFF59E0B)),
                  ),
                ),
              ),
              TextField(controller: _message, maxLines: 4, decoration: inputStyle('Your review (at least 10 characters)')),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
        FilledButton(onPressed: _busy ? null : _submit, child: Text(_busy ? 'Sending...' : 'Submit')),
      ],
    );
  }
}

class ContactPage extends StatefulWidget {
  const ContactPage({super.key, this.embedded = false});

  /// Inside the website's own scrolling page (no scroll view of its own).
  final bool embedded;

  @override
  State<ContactPage> createState() => _ContactPageState();
}

class _ContactPageState extends State<ContactPage> {
  final GlobalKey<FormState> _form = GlobalKey<FormState>();
  final Map<String, TextEditingController> _fields = <String, TextEditingController>{
    for (final String key in <String>['name', 'email', 'phone', 'subject', 'message']) key: TextEditingController(),
  };
  bool _busy = false;
  String? _status;
  bool _ok = false;

  @override
  void dispose() {
    for (final TextEditingController c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _status = null;
    });
    try {
      await ApiClient.instance.post('/api/contact', _fields.map((String k, TextEditingController c) => MapEntry<String, String>(k, c.text.trim())));
      for (final TextEditingController c in _fields.values) {
        c.clear();
      }
      setState(() {
        _ok = true;
        _status = 'Thanks for reaching out. We will get back to you soon.';
      });
    } on ApiException catch (error) {
      setState(() {
        _ok = false;
        _status = error.message;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _input(String key, String label, {int lines = 1, bool required = true, TextInputType? type, int min = 2}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: _fields[key],
        maxLines: lines,
        keyboardType: type,
        decoration: inputStyle(label),
        validator: required ? (String? v) => (v == null || v.trim().length < min) ? tr('Please fill this in (at least $min characters).') : null : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<Widget> children = <Widget>[
      Panel(
        title: 'Contact us',
        subtitle: 'Questions about renewals, documents or your account.',
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (_status != null) Notice(_status!, success: _ok),
              _input('name', 'Name'),
              _input('email', 'Email', type: TextInputType.emailAddress, min: 5),
              _input('phone', 'Phone (optional)', required: false, type: TextInputType.phone),
              _input('subject', 'Subject'),
              _input('message', 'Message', lines: 5, min: 10),
              FilledButton(onPressed: _busy ? null : _submit, child: Text(_busy ? 'Sending...' : 'Send message')),
            ],
          ),
        ),
      ),
    ];
    return widget.embedded ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children) : PageBody(maxWidth: 600, children: children);
  }
}
