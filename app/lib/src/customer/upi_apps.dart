import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' hide Text;
import 'package:url_launcher/url_launcher.dart';

import '../core/i18n.dart';
import '../core/widgets.dart';

/// A UPI app the customer can pay with. [schemes] are tried in order (Google Pay uses tez:// on Android, gpay:// on iOS).
class _UpiApp {
  const _UpiApp(this.name, this.schemes, this.color);
  final String name;
  final List<String> schemes;
  final Color color;
}

const List<_UpiApp> _apps = <_UpiApp>[
  _UpiApp('Google Pay', <String>['tez://upi/pay', 'gpay://upi/pay'], Color(0xFF1A73E8)),
  _UpiApp('PhonePe', <String>['phonepe://pay'], Color(0xFF5F259F)),
  _UpiApp('Paytm', <String>['paytmmp://pay'], Color(0xFF00BAF2)),
];

/// One-tap payment buttons for the UPI apps installed on the phone, with JMR's UPI ID, the amount and a note
/// already filled in. "Other UPI app" opens the phone's own chooser (BHIM, bank apps, Amazon Pay, ...).
/// On the website (no UPI apps) it shows the UPI ID with a copy button.
class UpiAppButtons extends StatefulWidget {
  const UpiAppButtons({super.key, required this.upiId, required this.payee, required this.amount, required this.note});
  final String upiId;
  final String payee;
  final num? amount;
  final String note;

  @override
  State<UpiAppButtons> createState() => _UpiAppButtonsState();
}

class _UpiAppButtonsState extends State<UpiAppButtons> {
  /// App name -> the link that opens it, for apps found on this phone.
  Map<String, Uri>? _installed;
  bool _anyUpi = false;
  bool _opened = false;

  String get _query {
    final Map<String, String> p = <String, String>{
      'pa': widget.upiId.trim(),
      if (widget.payee.trim().isNotEmpty) 'pn': widget.payee.trim(),
      if (widget.amount != null && widget.amount! > 0) 'am': widget.amount!.toStringAsFixed(2),
      'cu': 'INR',
      if (widget.note.trim().isNotEmpty) 'tn': widget.note.trim().substring(0, widget.note.trim().length.clamp(0, 50)),
    };
    return p.entries.map((MapEntry<String, String> e) => '${e.key}=${Uri.encodeComponent(e.value)}').join('&');
  }

  @override
  void initState() {
    super.initState();
    _detect();
  }

  Future<void> _detect() async {
    if (kIsWeb || widget.upiId.trim().isEmpty) {
      setState(() => _installed = <String, Uri>{});
      return;
    }
    final Map<String, Uri> found = <String, Uri>{};
    for (final _UpiApp app in _apps) {
      for (final String scheme in app.schemes) {
        final Uri uri = Uri.parse('$scheme?$_query');
        try {
          if (await canLaunchUrl(uri)) {
            found[app.name] = uri;
            break;
          }
        } on PlatformException {
          // Not declared in the app's allowed schemes; treat as not installed.
        }
      }
    }
    bool any = false;
    try {
      any = await canLaunchUrl(Uri.parse('upi://pay?$_query'));
    } on PlatformException {
      any = false;
    }
    if (mounted) {
      setState(() {
        _installed = found;
        _anyUpi = any;
      });
    }
  }

  Future<void> _open(Uri uri) async {
    final bool ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!mounted) return;
    if (ok) {
      setState(() => _opened = true);
    } else {
      showMessage(context, 'Could not open the app. Pay to the UPI ID shown and enter the UTR below.');
    }
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.upiId.trim()));
    if (mounted) showMessage(context, 'UPI ID copied.');
  }

  @override
  Widget build(BuildContext context) {
    if (widget.upiId.trim().isEmpty) return const SizedBox.shrink();
    final Map<String, Uri>? installed = _installed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const Text('Pay with a UPI app', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text(
          kIsWeb
              ? 'Open this page in the JMR app on your phone to pay in one tap, or pay to the UPI ID below from any UPI app.'
              : 'The UPI ID, amount and note are filled in for you. Check them in the app before you pay.',
          style: const TextStyle(color: kMuted, fontSize: 12),
        ),
        const SizedBox(height: 10),
        if (installed == null)
          const Padding(padding: EdgeInsets.all(8), child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final _UpiApp app in _apps)
                if (installed.containsKey(app.name))
                  FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: app.color, foregroundColor: Colors.white),
                    onPressed: () => _open(installed[app.name]!),
                    icon: const Icon(Icons.account_balance_wallet_outlined, size: 18),
                    label: Text(app.name),
                  ),
              if (!kIsWeb && (_anyUpi || installed.isEmpty))
                OutlinedButton.icon(
                  onPressed: () => _open(Uri.parse('upi://pay?$_query')),
                  icon: const Icon(Icons.apps, size: 18),
                  label: Text(installed.isEmpty ? 'Open a UPI app' : 'Other UPI app'),
                ),
              OutlinedButton.icon(onPressed: _copy, icon: const Icon(Icons.copy, size: 18), label: const Text('Copy UPI ID')),
            ],
          ),
        if (_opened) ...<Widget>[
          const SizedBox(height: 10),
          const Notice('After paying, come back here and enter the UTR / transaction ID and a screenshot of the payment.', success: true),
        ],
      ],
    );
  }
}
