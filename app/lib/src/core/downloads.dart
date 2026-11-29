import 'package:material_ui/material_ui.dart' hide Text;
import 'package:url_launcher/url_launcher.dart';

import 'api.dart';
import 'i18n.dart';
import 'widgets.dart';

/// Opens a JMR PDF (kind: summary, card or licence) through a short-lived link from the API.
/// Web opens it in a new tab; Android and iOS hand it to the device's browser or PDF viewer.
Future<void> openVehicleDocument(BuildContext context, String vehicleId, String kind) async {
  try {
    final dynamic data = await ApiClient.instance.post('/api/download-links', <String, dynamic>{'vehicle_id': vehicleId, 'kind': kind});
    final Uri target = ApiClient.instance.uri('${(data as Map)['path']}');
    final bool opened = await launchUrl(target, mode: LaunchMode.externalApplication, webOnlyWindowName: '_blank');
    if (!opened && context.mounted) showMessage(context, 'Could not open the download.');
  } on ApiException catch (error) {
    if (context.mounted) showMessage(context, error.message);
  }
}

/// Opens an uploaded vehicle file or a payment receipt through a 2-minute link, so it also works on
/// Android/iOS, where the device browser does not carry the app's sign-in.
Future<void> openSecureDownload(BuildContext context, {String? documentId, String? transactionId}) async {
  try {
    final dynamic data = await ApiClient.instance.post('/api/download-links', <String, dynamic>{
      'kind': documentId != null ? 'file' : 'receipt',
      'document_id': ?documentId,
      'transaction_id': ?transactionId,
    });
    final Uri target = ApiClient.instance.uri('${(data as Map)['path']}');
    final bool opened = await launchUrl(target, mode: LaunchMode.externalApplication, webOnlyWindowName: '_blank');
    if (!opened && context.mounted) showMessage(context, 'Could not open the download.');
  } on ApiException catch (error) {
    if (context.mounted) showMessage(context, error.message);
  }
}

Future<void> openExternal(BuildContext context, Uri target) async {
  final bool opened = await launchUrl(target, mode: LaunchMode.externalApplication, webOnlyWindowName: '_blank');
  if (!opened && context.mounted) showMessage(context, 'Could not open the link.');
}

/// The JMR templates (RC Card and Licence Card), loaded once and shared by every download button.
Future<List<Json>>? _templates;

/// Called on sign-in and sign-out: what is switched off depends on who is signed in.
void clearDocumentTemplateCache() => _templates = null;
Future<List<Json>> _loadTemplates() => _templates ??= ApiClient.instance.items('/api/document-templates').catchError((Object _) {
  _templates = null;
  return <Json>[];
});

/// Download buttons for a vehicle's JMR documents, named as the admin set them; switched-off templates are hidden.
/// The Licence Card appears only when a licence number is saved.
class DownloadButtons extends StatelessWidget {
  const DownloadButtons({super.key, required this.vehicle});
  final Json vehicle;

  static const Map<String, IconData> _icons = <String, IconData>{'card': Icons.credit_card, 'licence': Icons.badge_outlined, 'rc_html': Icons.article_outlined, 'dl_html': Icons.assignment_ind_outlined};

  @override
  Widget build(BuildContext context) {
    final String id = '${vehicle['id']}';
    final bool hasLicence = '${vehicle['driving_license'] ?? ''}'.trim().isNotEmpty;
    return FutureBuilder<List<Json>>(
      future: _loadTemplates(),
      builder: (BuildContext context, AsyncSnapshot<List<Json>> snap) {
        final List<Json> items =
            snap.data ??
            <Json>[
              <String, dynamic>{'kind': 'rc_html', 'name': 'RC Card (Govt. Format)', 'enabled': true},
              <String, dynamic>{'kind': 'dl_html', 'name': 'DL Card (Govt. Format)', 'enabled': true},
            ];
        final List<Json> shown = items.where((Json t) => t['enabled'] == true && (t['kind'] != 'licence' || hasLicence)).toList();
        if (shown.isEmpty) return const Text('No documents are available right now.', style: TextStyle(color: kMuted));
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            for (int i = 0; i < shown.length; i++)
              (i == 0 ? FilledButton.icon : OutlinedButton.icon)(
                onPressed: () => openVehicleDocument(context, id, '${shown[i]['kind']}'),
                icon: Icon(_icons['${shown[i]['kind']}'] ?? Icons.picture_as_pdf_outlined),
                label: Text('${shown[i]['name']}'),
              ),
          ],
        );
      },
    );
  }
}
