import 'package:material_ui/material_ui.dart' hide Text;
import 'package:url_launcher/url_launcher.dart';

import 'api.dart';
import 'i18n.dart';

/// JMR's support contacts (call, WhatsApp chat, WhatsApp group/channel, email, hours, address).
/// Set by the admin under Settings → Business → Customer support contacts, and read here from the public endpoint.
class SupportContacts {
  SupportContacts._();
  static final SupportContacts instance = SupportContacts._();

  final ValueNotifier<Json> data = ValueNotifier<Json>(<String, dynamic>{});
  bool _loading = false;

  String _v(String k) => '${data.value[k] ?? ''}'.trim();
  String get phone => _v('phone');
  String get whatsappNumber => _v('whatsapp_number');
  String get groupUrl => _v('whatsapp_group_url');
  String get channelUrl => _v('whatsapp_channel_url');
  String get email => _v('email');
  String get hours => _v('hours');
  String get address => _v('address');

  /// What "Invite friends" shares: the admin's app link, else the website address.
  String get shareLink => _v('share_link').isNotEmpty ? _v('share_link') : _v('site_url');

  bool get hasAny => phone.isNotEmpty || whatsappNumber.isNotEmpty || groupUrl.isNotEmpty || channelUrl.isNotEmpty || email.isNotEmpty;

  Future<void> refresh() async {
    if (_loading) return;
    _loading = true;
    try {
      data.value = await ApiClient.instance.getMap('/api/public/support-contacts');
    } catch (_) {
      // Keep the last known contacts; the message form still works without them.
    } finally {
      _loading = false;
    }
  }

  /// Used by the admin settings page so a saved change shows straight away.
  void set(Json value) => data.value = value;

  /// Indian 10-digit numbers get the 91 country code for WhatsApp links.
  static String waDigits(String n) {
    final String d = n.replaceAll(RegExp(r'\D'), '');
    return d.length == 10 ? '91$d' : d;
  }

  Future<void> _open(BuildContext context, Uri uri) async {
    final bool ok = await launchUrl(uri, mode: LaunchMode.externalApplication, webOnlyWindowName: '_blank');
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not open the link on this device.')));
    }
  }

  Future<void> call(BuildContext context) => _open(context, Uri.parse('tel:${phone.replaceAll(RegExp(r'[^\d+]'), '')}'));
  Future<void> chat(BuildContext context, {String message = 'Hi JMR, I need help with my vehicle.'}) =>
      _open(context, Uri.parse('https://wa.me/${waDigits(whatsappNumber)}?text=${Uri.encodeComponent(message)}'));
  Future<void> openGroup(BuildContext context) => _open(context, Uri.parse(groupUrl));
  Future<void> openChannel(BuildContext context) => _open(context, Uri.parse(channelUrl));
  /// Shares JMR with a friend on WhatsApp.
  Future<void> invite(BuildContext context) {
    final String link = shareLink;
    final String message = 'I use Lalitha JMR Transport Services to track my vehicle insurance, fitness, PUC, tax and permits '
        'and get reminders before they expire.${link.isEmpty ? '' : ' Try it: $link'}';
    return _open(context, Uri.parse('https://wa.me/?text=${Uri.encodeComponent(message)}'));
  }

  Future<void> mail(BuildContext context) => _open(context, Uri(scheme: 'mailto', path: email, query: 'subject=${Uri.encodeComponent('JMR app support')}'));
}
