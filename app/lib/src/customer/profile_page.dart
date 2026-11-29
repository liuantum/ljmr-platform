import 'package:material_ui/material_ui.dart' hide Text;

import '../core/api.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/session.dart';
import '../core/widgets.dart';
import 'ui.dart';

/// Profile and password, used by customers, staff and admins.
class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key, this.reloadKey});
  final Object? reloadKey;

  @override
  Widget build(BuildContext context) {
    return Loader<Json>(
      reloadKey: reloadKey,
      load: () async => asMap((await ApiClient.instance.getMap('/api/profile'))['profile']),
      builder: (BuildContext context, Json profile, Future<void> Function() reload) => PageBody(
        maxWidth: 620,
        children: <Widget>[
          _ProfileForm(profile: profile),
          const _PasswordForm(),
        ],
      ),
    );
  }
}

class _ProfileForm extends StatefulWidget {
  const _ProfileForm({required this.profile});
  final Json profile;

  @override
  State<_ProfileForm> createState() => _ProfileFormState();
}

class _ProfileFormState extends State<_ProfileForm> {
  static const List<(String, String)> _keys = <(String, String)>[
    ('full_name', 'Full name'),
    ('phone', 'Mobile number'),
    ('address', 'Address'),
    ('city', 'City'),
    ('state', 'State'),
    ('postal_code', 'PIN code'),
  ];
  late final Map<String, TextEditingController> _c = <String, TextEditingController>{
    for (final (String, String) k in _keys) k.$1: TextEditingController(text: '${widget.profile[k.$1] ?? ''}'),
  };
  late bool _whatsapp = widget.profile['whatsapp_opt_in'] == true;
  // Customers reset a forgotten password with their date of birth (no WhatsApp code).
  late DateTime? _dob = parseDate(widget.profile['date_of_birth']);
  bool _busy = false;

  bool get _isCustomer => '${widget.profile['role']}' == 'customer';

  @override
  void dispose() {
    for (final TextEditingController c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    await runAction(
      context,
      () => ApiClient.instance.patch('/api/profile', <String, dynamic>{
        for (final MapEntry<String, TextEditingController> e in _c.entries) e.key: e.value.text.trim(),
        if (_isCustomer) 'whatsapp_opt_in': _whatsapp,
        if (_isCustomer && _dob != null) 'date_of_birth': isoDate(_dob!),
      }),
      success: 'Profile saved.',
    );
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Panel(
      title: 'Profile',
      subtitle: '${widget.profile['email'] ?? ''}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (final (String, String) k in _keys)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: TextField(controller: _c[k.$1], decoration: inputStyle(k.$2)),
            ),
          if (_isCustomer) ...<Widget>[
            DobField(value: _dob, onChanged: (DateTime? d) => setState(() => _dob = d)),
            const Padding(
              padding: EdgeInsets.only(top: 4, bottom: 8),
              child: Text('Used to reset your password if you forget it.', style: TextStyle(color: kMuted, fontSize: 12)),
            ),
          ],
          if (_isCustomer)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _whatsapp,
              onChanged: (bool v) => setState(() => _whatsapp = v),
              title: const Text('WhatsApp renewal reminders'),
            ),
          FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? 'Saving...' : 'Save profile')),
        ],
      ),
    );
  }
}

class _PasswordForm extends StatefulWidget {
  const _PasswordForm();

  @override
  State<_PasswordForm> createState() => _PasswordFormState();
}

class _PasswordFormState extends State<_PasswordForm> {
  final TextEditingController _current = TextEditingController();
  final TextEditingController _next = TextEditingController();
  final TextEditingController _repeat = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _repeat.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_next.text.length < 12) {
      showMessage(context, 'Choose a new password with at least 12 characters.');
      return;
    }
    if (_next.text != _repeat.text) {
      showMessage(context, 'The new passwords do not match.');
      return;
    }
    setState(() => _busy = true);
    final bool ok = await runAction(
      context,
      () => ApiClient.instance.patch('/api/profile/password', <String, dynamic>{'current_password': _current.text, 'new_password': _next.text}),
    );
    // The server signs out every session after a password change.
    if (ok) await AppSession.instance.expire();
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Panel(
      title: 'Change password',
      subtitle: 'You will be signed out on all devices and need to sign in again.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          TextField(controller: _current, obscureText: true, decoration: inputStyle('Current password')),
          const SizedBox(height: 12),
          TextField(controller: _next, obscureText: true, decoration: inputStyle('New password (12+ characters)')),
          const SizedBox(height: 12),
          TextField(controller: _repeat, obscureText: true, decoration: inputStyle('Repeat new password')),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: _busy ? null : _save, child: const Text('Change password')),
        ],
      ),
    );
  }
}
