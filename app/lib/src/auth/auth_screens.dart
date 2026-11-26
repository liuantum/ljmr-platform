import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/brand.dart';
import '../core/config.dart';
import '../core/session.dart';
import '../core/widgets.dart';
import '../public/site_art.dart';
import '../public/site_pages.dart' show SceneCard;
import '../public/site_style.dart';

/// Layout shared by sign-in, create-account and password reset, in the public website's style:
/// a warm panel with the headline and road illustration on the left, the form on the right (stacked on phones).
class AuthFrame extends StatelessWidget {
  const AuthFrame({
    super.key,
    required this.eyebrow,
    required this.first,
    required this.second,
    required this.intro,
    required this.title,
    required this.child,
    this.subtitle,
  });
  final String eyebrow;
  final String first;
  final String second;
  final String intro;
  final String title;
  final String? subtitle;
  final Widget child;

  /// Inputs, buttons and text in the site's look (DM Sans, square-ish corners, JMR red).
  static ThemeData theme(ThemeData base) {
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(borderRadius: BorderRadius.circular(4), borderSide: BorderSide(color: color, width: width));
    return base.copyWith(
      textTheme: base.textTheme.apply(fontFamily: Site.font),
      primaryTextTheme: base.primaryTextTheme.apply(fontFamily: Site.font),
      inputDecorationTheme: base.inputDecorationTheme.copyWith(
        filled: true,
        fillColor: Colors.white,
        border: border(Site.line),
        enabledBorder: border(Site.line),
        focusedBorder: border(Site.red, 1.4),
        labelStyle: Site.text(14, color: Site.body),
        floatingLabelStyle: Site.text(13, weight: FontWeight.w500, color: Site.red),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: Site.redDeep,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
          textStyle: Site.text(15, weight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: Site.red, textStyle: Site.text(13.5, weight: FontWeight.w600))),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: Site.ink,
          side: const BorderSide(color: Site.line),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          selectedBackgroundColor: Site.rose,
          selectedForegroundColor: Site.redDeep,
          side: const BorderSide(color: Site.line),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
        ),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith((Set<WidgetState> s) => s.contains(WidgetState.selected) ? Site.redDeep : null),
      ),
    );
  }

  Widget _back(BuildContext context, {Color color = Site.ink}) => MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: () => Navigator.of(context).maybePop(),
          child: Row(mainAxisSize: MainAxisSize.min, children: <Widget>[
            Icon(Icons.arrow_back, size: 17, color: color),
            const SizedBox(width: 8),
            Text('Back to site', style: Site.text(13.5, weight: FontWeight.w600, color: color)),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final bool wide = Site.wide(context);
    final bool canPop = Navigator.of(context).canPop();
    final Widget form = Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: <Widget>[
      if (wide) ...<Widget>[
        Text(title, style: Site.text(32, weight: FontWeight.w500, color: Site.ink, spacing: -1, height: 1.15)),
        if (subtitle != null) ...<Widget>[const SizedBox(height: 8), Text(subtitle!, style: Site.text(14.5, color: Site.body, height: 1.6))],
        const SizedBox(height: 28),
      ],
      child,
    ]);
    final Widget body = wide
        ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: <Widget>[
            SizedBox(
              width: (MediaQuery.sizeOf(context).width * 0.44).clamp(420.0, 640.0),
              child: Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: <Color>[Site.heroTop, Color(0xFFF1EAE1), Site.heroBottom]),
                ),
                child: SafeArea(
                  child: ListView(padding: const EdgeInsets.fromLTRB(48, 36, 48, 40), children: <Widget>[
                    Row(children: <Widget>[
                      const BrandLogo(height: 50, alignment: Alignment.centerLeft),
                      const Spacer(),
                      if (canPop) _back(context),
                    ]),
                    const SizedBox(height: 56),
                    Eyebrow(eyebrow, dot: true),
                    const SizedBox(height: 20),
                    Site.headline(first, second, size: 52),
                    const SizedBox(height: 18),
                    Text(intro, style: Site.text(15, color: Site.body, height: 1.7)),
                    const SizedBox(height: 40),
                    const SceneCard(aspect: 716 / 470, child: RoadScene()),
                    const SizedBox(height: 28),
                    Wrap(spacing: 18, runSpacing: 10, children: <Widget>[
                      for (final (IconData, String) t in const <(IconData, String)>[
                        (Icons.verified_user_outlined, 'Your records stay private'),
                        (Icons.event_available_outlined, 'Dates at a glance'),
                      ])
                        Row(mainAxisSize: MainAxisSize.min, children: <Widget>[
                          Icon(t.$1, size: 17, color: Site.body),
                          const SizedBox(width: 8),
                          Text(t.$2, style: Site.text(12.5, color: Site.body)),
                        ]),
                    ]),
                  ]),
                ),
              ),
            ),
            Expanded(
              child: SafeArea(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 48),
                    child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 440), child: form),
                  ),
                ),
              ),
            ),
          ])
        : SafeArea(
            child: ListView(padding: const EdgeInsets.fromLTRB(20, 12, 20, 32), children: <Widget>[
              Row(children: <Widget>[
                if (canPop)
                  IconButton(tooltip: 'Back', onPressed: () => Navigator.of(context).maybePop(), icon: const Icon(Icons.arrow_back, color: Site.ink)),
                const BrandLogo(height: 40, alignment: Alignment.centerLeft),
              ]),
              const SizedBox(height: 28),
              Eyebrow(eyebrow, dot: true),
              const SizedBox(height: 14),
              Site.headline(first, second, size: 36),
              const SizedBox(height: 12),
              Text(intro, style: Site.text(14.5, color: Site.body, height: 1.65)),
              const SizedBox(height: 28),
              form,
            ]),
          );
    return Theme(data: theme(Theme.of(context)), child: Scaffold(backgroundColor: Site.paper, body: body));
  }
}

/// "Sign in | Create account" tabs with the site's red underline.
class _AuthTabs extends StatelessWidget {
  const _AuthTabs({required this.register, required this.onChanged});
  final bool register;
  final ValueChanged<bool> onChanged;

  Widget _tab(String label, bool value) {
    final bool active = register == value;
    return Expanded(
      child: InkWell(
        onTap: () => onChanged(value),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: active ? Site.red : Colors.transparent, width: 2))),
          alignment: Alignment.center,
          child: Text(label, style: Site.text(15, weight: active ? FontWeight.w600 : FontWeight.w400, color: active ? Site.ink : Site.body)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Site.line))),
      child: Row(children: <Widget>[_tab('Sign in', false), _tab('Create account', true)]),
    );
  }
}

class LoginScreen extends StatelessWidget {
  const LoginScreen({super.key});
  @override
  Widget build(BuildContext context) => const AuthScreen();
}

class RegisterScreen extends StatelessWidget {
  const RegisterScreen({super.key});
  @override
  Widget build(BuildContext context) => const AuthScreen(register: true);
}

/// Sign in and create-account, as two tabs under the JMR header.
class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key, this.register = false});
  final bool register;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  late bool _register = widget.register;
  String? _prefilledPhone;
  String? _prefilledPassword;

  void _switchToRegister(String phone, String password) {
    setState(() {
      _register = true;
      _prefilledPhone = phone;
      _prefilledPassword = password;
    });
    if (mounted) {
      showMessage(context, 'No account found for this mobile number. Complete quick signup to get started.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthFrame(
      eyebrow: _register ? 'Create your account' : 'Welcome back',
      first: _register ? 'Start your' : 'Good to see you',
      second: _register ? 'vehicle file.' : 'again.',
      intro: _register
          ? 'Add your vehicles once. JMR keeps the dates and reminds you before anything expires.'
          : 'Sign in to see your vehicles, upcoming dates and renewals in one place.',
      title: _register ? 'Create your account' : 'Sign in',
      subtitle: _register ? 'It takes about two minutes.' : 'Use your mobile number or email address.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _AuthTabs(register: _register, onChanged: (bool v) => setState(() => _register = v)),
          const SizedBox(height: 24),
          if (_register)
            _RegisterForm(initialPhone: _prefilledPhone, initialPassword: _prefilledPassword)
          else
            _LoginForm(onRegister: () => setState(() => _register = true), onRedirectToRegister: _switchToRegister),
        ],
      ),
    );
  }
}

/// True when the text looks like a phone number rather than an email.
bool _looksLikePhone(String value) => value.isNotEmpty && !value.contains('@') && RegExp(r'^[+\d\s-]+$').hasMatch(value);

class _LoginForm extends StatefulWidget {
  const _LoginForm({required this.onRegister, this.onRedirectToRegister});
  final VoidCallback onRegister;
  final void Function(String phone, String password)? onRedirectToRegister;

  @override
  State<_LoginForm> createState() => _LoginFormState();
}

class _LoginFormState extends State<_LoginForm> {
  final GlobalKey<FormState> _form = GlobalKey<FormState>();
  final TextEditingController _id = TextEditingController();
  final TextEditingController _password = TextEditingController();
  final TextEditingController _otpCode = TextEditingController();
  bool _busy = false;
  bool _hide = true;
  bool _remember = true;
  bool _useOtp = false;
  bool _otpSent = false;
  String? _error;
  String? _info;

  @override
  void initState() {
    super.initState();
    _id.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _id.dispose();
    _password.dispose();
    _otpCode.dispose();
    super.dispose();
  }

  Future<void> _requestLoginOtp() async {
    final String phone = _id.text.trim();
    final String digits = phone.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 10) {
      setState(() => _error = 'Enter a valid 10-digit mobile number.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    try {
      final Json res = await ApiClient.instance.post('/api/auth/otp/request', <String, dynamic>{'phone': phone, 'purpose': 'login'});
      setState(() {
        _otpSent = true;
        _info = 'OTP sent via ${(res['channel'] ?? 'WhatsApp').toString().toUpperCase()}. Enter the 6-digit code below.';
      });
    } on ApiException catch (err) {
      setState(() => _error = err.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verifyLoginOtp() async {
    final String code = _otpCode.text.trim();
    if (code.length != 6) {
      setState(() => _error = 'Enter the 6-digit code.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AppSession.instance.loginWithOtp(_id.text.trim(), code, remember: _remember);
      if (mounted) Navigator.of(context).popUntil((Route<dynamic> route) => route.isFirst);
    } on ApiException catch (err) {
      setState(() => _error = err.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool?> _show2FaDialog(TwoFactorChallenge challenge) {
    final TextEditingController codeCtrl = TextEditingController();
    bool verifying = false;
    String? dialogErr;
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext ctx) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setModalState) => AlertDialog(
          title: const Row(
            children: <Widget>[
              Icon(Icons.security, color: kBrand),
              SizedBox(width: 8),
              Text('Two-Factor Verification'),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                'A 6-digit verification code was sent to ${challenge.phoneMasked} via ${challenge.channel.toUpperCase()}.',
                style: const TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              if (dialogErr != null) Notice(dialogErr!),
              TextField(
                controller: codeCtrl,
                keyboardType: TextInputType.number,
                maxLength: 6,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 20, letterSpacing: 8, fontWeight: FontWeight.bold),
                decoration: inputStyle('6-digit code'),
              ),
            ],
          ),
          actions: <Widget>[
            TextButton(onPressed: verifying ? null : () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
            FilledButton(
              onPressed: verifying
                  ? null
                  : () async {
                      final String c = codeCtrl.text.trim();
                      if (c.length != 6) {
                        setModalState(() => dialogErr = 'Enter all 6 digits.');
                        return;
                      }
                      setModalState(() {
                        verifying = true;
                        dialogErr = null;
                      });
                      try {
                        await AppSession.instance.verify2fa(challenge.tempToken, c, remember: _remember);
                        if (ctx.mounted) Navigator.of(ctx).pop(true);
                      } on ApiException catch (e) {
                        if (ctx.mounted) {
                          setModalState(() {
                            verifying = false;
                            dialogErr = e.message;
                          });
                        }
                      }
                    },
              child: Text(verifying ? 'Verifying...' : 'Verify'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final TwoFactorChallenge? challenge = await AppSession.instance.login(_id.text.trim(), _password.text, remember: _remember);
      if (challenge != null && mounted) {
        final bool? verified = await _show2FaDialog(challenge);
        if (verified == true && mounted) {
          Navigator.of(context).popUntil((Route<dynamic> route) => route.isFirst);
        }
        return;
      }
      if (mounted) Navigator.of(context).popUntil((Route<dynamic> route) => route.isFirst);
    } on ApiException catch (error) {
      if (mounted) {
        if (error.statusCode == 404 || error.message.toLowerCase().contains('no account found') || error.message.toLowerCase().contains('sign up')) {
          widget.onRedirectToRegister?.call(_id.text.trim(), _password.text);
          return;
        }
        setState(() => _error = error.message);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool phone = _looksLikePhone(_id.text.trim());
    return AutofillGroup(
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (_error != null) Notice(_error!),
            if (_info != null) Notice(_info!, success: true),
            Row(
              children: <Widget>[
                Expanded(
                  child: SegmentedButton<bool>(
                    showSelectedIcon: false,
                    style: SegmentedButton.styleFrom(selectedBackgroundColor: kBrand.withValues(alpha: 0.12), selectedForegroundColor: kBrand),
                    segments: const <ButtonSegment<bool>>[
                      ButtonSegment<bool>(value: false, label: Text('Password')),
                      ButtonSegment<bool>(value: true, label: Text('WhatsApp OTP')),
                    ],
                    selected: <bool>{_useOtp},
                    onSelectionChanged: (Set<bool> v) => setState(() {
                      _useOtp = v.first;
                      _error = null;
                      _info = null;
                    }),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _id,
              keyboardType: _useOtp ? TextInputType.phone : TextInputType.emailAddress,
              autofillHints: const <String>[AutofillHints.email, AutofillHints.telephoneNumber],
              textInputAction: _useOtp ? TextInputAction.done : TextInputAction.next,
              decoration: InputDecoration(
                labelText: _useOtp ? 'Mobile number' : 'Mobile number or email',
                isDense: true,
                prefixIcon: phone || _useOtp
                    ? const Padding(
                        padding: EdgeInsets.only(left: 12, right: 8),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Icon(Icons.phone_iphone, size: 18, color: kMuted),
                            SizedBox(width: 6),
                            Text('+91', style: TextStyle(fontWeight: FontWeight.w600)),
                          ],
                        ),
                      )
                    : const Icon(Icons.person_outline),
              ),
              validator: (String? v) {
                final String value = (v ?? '').trim();
                if (!_useOtp && value.contains('@')) return RegExp(r'^\S+@\S+\.\S+$').hasMatch(value) ? null : 'Enter a valid email address.';
                final String digits = value.replaceAll(RegExp(r'\D'), '');
                return digits.length >= 10 ? null : 'Enter your 10-digit mobile number.';
              },
            ),
            const SizedBox(height: 12),
            if (!_useOtp) ...<Widget>[
              TextFormField(
                controller: _password,
                obscureText: _hide,
                autofillHints: const <String>[AutofillHints.password],
                decoration: InputDecoration(
                  labelText: 'Password',
                  isDense: true,
                  prefixIcon: const Icon(Icons.lock_outline),
                  suffixIcon: IconButton(
                    tooltip: _hide ? 'Show password' : 'Hide password',
                    icon: Icon(_hide ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                    onPressed: () => setState(() => _hide = !_hide),
                  ),
                ),
                validator: (String? v) => (v == null || v.isEmpty) ? 'Enter your password.' : null,
                onFieldSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: 4),
              Row(
                children: <Widget>[
                  if (AppConfig.isMobileApp) ...<Widget>[
                    Checkbox(value: _remember, onChanged: (bool? v) => setState(() => _remember = v ?? true)),
                    const Text('Remember me'),
                  ],
                  const Spacer(),
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () =>
                              Navigator.of(context)
                                  .push(MaterialPageRoute<void>(builder: (_) => ForgotPasswordScreen(email: _id.text.contains('@') ? _id.text.trim() : ''))),
                    child: const Text('Forgot password?'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              FilledButton(onPressed: _busy ? null : _submit, child: Text(_busy ? 'Signing in...' : 'Sign in')),
            ] else ...<Widget>[
              if (!_otpSent)
                FilledButton.icon(
                  onPressed: _busy ? null : _requestLoginOtp,
                  icon: const Icon(Icons.send_outlined),
                  label: Text(_busy ? 'Sending OTP...' : 'Send OTP on WhatsApp / SMS'),
                )
              else ...<Widget>[
                TextField(
                  controller: _otpCode,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 20, letterSpacing: 6, fontWeight: FontWeight.bold),
                  decoration: inputStyle('6-digit code'),
                ),
                const SizedBox(height: 8),
                FilledButton(onPressed: _busy ? null : _verifyLoginOtp, child: Text(_busy ? 'Verifying...' : 'Verify & Sign in')),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    TextButton(onPressed: _busy ? null : _requestLoginOtp, child: const Text('Resend code')),
                    TextButton(
                      onPressed: () => setState(() {
                        _otpSent = false;
                        _otpCode.clear();
                      }),
                      child: const Text('Change mobile number'),
                    ),
                  ],
                ),
              ],
            ],
            const SizedBox(height: 8),
            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                const Text('New to Lalitha JMR?', style: TextStyle(color: kMuted)),
                TextButton(onPressed: _busy ? null : widget.onRegister, child: const Text('Register')),
              ],
            ),
            if (AppConfig.isMobileApp)
              const Text(
                'JMR admin and staff sign in on the web portal.',
                textAlign: TextAlign.center,
                style: TextStyle(color: kMuted, fontSize: 12),
              ),
          ],
        ),
      ),
    );
  }
}

class _RegisterForm extends StatefulWidget {
  const _RegisterForm({this.initialPhone, this.initialPassword});
  final String? initialPhone;
  final String? initialPassword;

  @override
  State<_RegisterForm> createState() => _RegisterFormState();
}

class _RegisterFormState extends State<_RegisterForm> {
  final GlobalKey<FormState> _form = GlobalKey<FormState>();
  final TextEditingController _name = TextEditingController();
  final TextEditingController _email = TextEditingController();
  late final TextEditingController _phone = TextEditingController(text: widget.initialPhone ?? '');
  late final TextEditingController _password = TextEditingController(text: widget.initialPassword ?? '');
  final TextEditingController _otpCode = TextEditingController();
  bool _accept = false;
  bool _hide = true;
  bool _busy = false;
  bool _otpSent = false;
  bool _sendingOtp = false;
  String? _error;
  String? _info;
  Json _legal = <String, dynamic>{};

  @override
  void initState() {
    super.initState();
    ApiClient.instance
        .getMap('/api/legal')
        .then((Json data) {
          if (mounted) setState(() => _legal = data);
        })
        .catchError((Object _) {});
  }

  @override
  void dispose() {
    for (final TextEditingController c in <TextEditingController>[_name, _email, _phone, _password, _otpCode]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _requestWhatsAppOtp() async {
    final String digits = _phone.text.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 10) {
      setState(() => _error = 'Enter a valid 10-digit mobile number first.');
      return;
    }
    setState(() {
      _sendingOtp = true;
      _error = null;
      _info = null;
    });
    try {
      final Json res = await ApiClient.instance.post('/api/auth/otp/request', <String, dynamic>{'phone': _phone.text.trim(), 'purpose': 'register'});
      setState(() {
        _otpSent = true;
        _info = '6-digit verification code sent via ${(res['channel'] ?? 'WhatsApp').toString().toUpperCase()}. Enter it below.';
      });
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _sendingOtp = false);
    }
  }

  void _showPolicy(String title, String key) {
    final String body = '${_legal[key] ?? ''}'.trim();
    showDialog<void>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(title),
        content: SizedBox(width: 520, child: SingleChildScrollView(child: Text(body.isEmpty ? 'This policy has not been published yet.' : body))),
        actions: <Widget>[TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close'))],
      ),
    );
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    if (!_accept) {
      setState(() => _error = 'Accept the terms and privacy policy to continue.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final Json payload = <String, dynamic>{
      'full_name': _name.text.trim(),
      'email': _email.text.trim(),
      'phone': _phone.text.trim(),
      'password': _password.text,
      if (_otpCode.text.trim().isNotEmpty) 'otp_code': _otpCode.text.trim(),
      'accept_terms': true,
      // WhatsApp reminders are on for every new customer; they can switch them off later in Profile.
      'whatsapp_opt_in': true,
    };
    try {
      await AppSession.instance.register(payload);
      if (mounted) Navigator.of(context).popUntil((Route<dynamic> route) => route.isFirst);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (_error != null) Notice(_error!),
          if (_info != null) Notice(_info!, success: true),
          TextFormField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Full name', isDense: true, prefixIcon: Icon(Icons.person_outline)),
            validator: (String? v) => (v == null || v.trim().length < 2) ? 'Enter your name.' : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            decoration: InputDecoration(
              labelText: 'Mobile number',
              isDense: true,
              prefixIcon: const Padding(
                padding: EdgeInsets.only(left: 14, right: 8, top: 12),
                child: Text('+91', style: TextStyle(fontWeight: FontWeight.w600)),
              ),
              suffixIcon: !_otpSent
                  ? TextButton(onPressed: _sendingOtp ? null : _requestWhatsAppOtp, child: Text(_sendingOtp ? 'Sending...' : 'Verify via WhatsApp'))
                  : const Icon(Icons.check_circle, color: Color(0xFF0F9D7A), size: 20),
            ),
            validator: (String? v) {
              String digits = (v ?? '').replaceAll(RegExp(r'\D'), '');
              if (digits.length == 12 && digits.startsWith('91')) digits = digits.substring(2);
              return RegExp(r'^[6-9]\d{9}$').hasMatch(digits) ? null : 'Enter a valid 10-digit mobile number.';
            },
          ),
          if (_otpSent) ...<Widget>[
            const SizedBox(height: 12),
            TextFormField(
              controller: _otpCode,
              keyboardType: TextInputType.number,
              maxLength: 6,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 18, letterSpacing: 6, fontWeight: FontWeight.bold),
              decoration: inputStyle(
                '6-digit WhatsApp OTP',
                suffix: TextButton(onPressed: _sendingOtp ? null : _requestWhatsAppOtp, child: const Text('Resend')),
              ),
              validator: (String? v) => (v == null || v.trim().length != 6) ? 'Enter the 6-digit WhatsApp OTP.' : null,
            ),
          ],
          const SizedBox(height: 12),
          TextFormField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(labelText: 'Email', isDense: true, prefixIcon: Icon(Icons.mail_outline)),
            validator: (String? v) => RegExp(r'^\S+@\S+\.\S+$').hasMatch((v ?? '').trim()) ? null : 'Enter your email address.',
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _password,
            obscureText: _hide,
            decoration: InputDecoration(
              labelText: 'Password',
              helperText: 'At least 8 characters',
              isDense: true,
              prefixIcon: const Icon(Icons.lock_outline),
              suffixIcon: IconButton(
                tooltip: _hide ? 'Show password' : 'Hide password',
                icon: Icon(_hide ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                onPressed: () => setState(() => _hide = !_hide),
              ),
            ),
            validator: (String? v) => (v == null || v.length < 8) ? 'Password must be at least 8 characters.' : null,
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _accept,
            onChanged: (bool? v) => setState(() => _accept = v ?? false),
            title: const Text('I accept the terms and the privacy policy'),
          ),
          Wrap(
            children: <Widget>[
              TextButton(onPressed: () => _showPolicy('Terms and conditions', 'terms_conditions'), child: const Text('Read terms')),
              TextButton(onPressed: () => _showPolicy('Privacy policy', 'privacy_policy'), child: const Text('Privacy policy')),
              TextButton(onPressed: () => _showPolicy('Refund policy', 'refund_policy'), child: const Text('Refund policy')),
            ],
          ),
          const SizedBox(height: 8),
          FilledButton(onPressed: _busy ? null : _submit, child: Text(_busy ? 'Creating account...' : 'Create account')),
        ],
      ),
    );
  }
}

/// Two steps: request a 6-digit code by email (or SMS), then set a new password with it.
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key, this.email = ''});
  final String email;

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  late final TextEditingController _email = TextEditingController(text: widget.email);
  final TextEditingController _code = TextEditingController();
  final TextEditingController _password = TextEditingController();
  final TextEditingController _repeat = TextEditingController();
  bool _codeSent = false;
  bool _busy = false;
  String? _error;
  String? _info;

  @override
  void dispose() {
    for (final TextEditingController c in <TextEditingController>[_email, _code, _password, _repeat]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _request() async {
    final String target = _email.text.trim();
    final bool isEmail = target.contains('@');
    final String digits = target.replaceAll(RegExp(r'\D'), '');

    if (!isEmail && digits.length < 10) {
      setState(() => _error = 'Enter a valid email address or 10-digit mobile number.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (isEmail) {
        await ApiClient.instance.post('/api/auth/forgot-password', <String, dynamic>{'email': target});
        setState(() {
          _codeSent = true;
          _info = 'A 6-digit reset code has been sent to your email. Valid for 20 minutes.';
        });
      } else {
        final Json res = await ApiClient.instance.post('/api/auth/otp/request', <String, dynamic>{'phone': target, 'purpose': 'reset_password'});
        setState(() {
          _codeSent = true;
          _info = 'A 6-digit reset code was sent via ${(res['channel'] ?? 'WhatsApp').toString().toUpperCase()}. Valid for 5 minutes.';
        });
      }
    } on ApiException catch (error) {
      setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reset() async {
    final String target = _email.text.trim();
    final bool isEmail = target.contains('@');

    // Customers need 8+ characters; the server asks staff and admins for 12+.
    if (_password.text.length < 8) {
      setState(() => _error = 'Choose a password with at least 8 characters.');
      return;
    }
    if (_password.text != _repeat.text) {
      setState(() => _error = 'The passwords do not match.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (isEmail) {
        await ApiClient.instance.post('/api/auth/reset-password', <String, dynamic>{'email': target, 'code': _code.text.trim(), 'password': _password.text});
      } else {
        await ApiClient.instance.post('/api/auth/reset-password-otp', <String, dynamic>{
          'phone': target,
          'code': _code.text.trim(),
          'password': _password.text,
        });
      }
      if (!mounted) return;
      showMessage(context, 'Password changed. Sign in with your new password.');
      Navigator.of(context).pop();
    } on ApiException catch (error) {
      setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthFrame(
      eyebrow: 'Reset password',
      first: 'Back on the road',
      second: 'in a minute.',
      intro: 'We will send a 6-digit code to your email (or by SMS). Enter it with a new password to sign in again.',
      title: 'Reset your password',
      subtitle: 'Enter the email or mobile number on your account.',
      child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (_error != null) Notice(_error!),
                if (_info != null) Notice(_info!, success: true),
                TextField(controller: _email, enabled: !_codeSent, keyboardType: TextInputType.emailAddress, decoration: inputStyle('Email or mobile number')),
                const SizedBox(height: 12),
                if (!_codeSent)
                  FilledButton(onPressed: _busy ? null : _request, child: Text(_busy ? 'Sending...' : 'Send reset code'))
                else ...<Widget>[
                  TextField(controller: _code, keyboardType: TextInputType.number, maxLength: 6, decoration: inputStyle('6-digit code')),
                  const SizedBox(height: 4),
                  TextField(controller: _password, obscureText: true, decoration: inputStyle('New password (12+ characters)')),
                  const SizedBox(height: 12),
                  TextField(controller: _repeat, obscureText: true, decoration: inputStyle('Repeat new password')),
                  const SizedBox(height: 16),
                  FilledButton(onPressed: _busy ? null : _reset, child: Text(_busy ? 'Saving...' : 'Set new password')),
                  TextButton(onPressed: _busy ? null : _request, child: const Text('Send a new code')),
                ],
              ],
            ),
    );
  }
}
