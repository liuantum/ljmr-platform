import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/image_upload.dart';
import '../core/session.dart';
import '../core/widgets.dart';

Tone _uploadTone(String? status) => switch (status) {
  'verified' => Tone.good('Verified'),
  'rejected' => Tone.bad('Rejected'),
  'pending' => Tone.warn('To check'),
  _ => Tone.neutral('Not uploaded'),
};

/// Verify or reject a customer's photo. Rejecting asks for a reason, which the customer sees.
Future<bool> reviewUpload(BuildContext context, Json item, String status) async {
  String note = '';
  if (status == 'rejected') {
    final String? reason = await promptText(context, 'Reject ${item['label']}', label: 'Reason the customer will see (e.g. photo is blurred)');
    if (reason == null || reason.trim().isEmpty) return false;
    note = reason.trim();
  }
  if (!context.mounted) return false;
  return runAction(
    context,
    () => ApiClient.instance.patch('/api/vehicle-uploads/${item['id']}', <String, dynamic>{'status': status, 'note': note}),
    success: status == 'verified' ? 'Marked verified. The customer was told.' : 'Rejected. The customer was asked to upload again.',
  );
}

/// One uploaded photo with its status and Verify / Reject buttons.
class UploadReviewTile extends StatelessWidget {
  const UploadReviewTile({super.key, required this.item, required this.onChanged, this.subtitle});
  final Json item;
  final VoidCallback onChanged;
  final String? subtitle;

  static String _digits(String raw) => raw.replaceAll(RegExp(r'\D'), '');

  static String _waNumber(String raw) {
    final String d = _digits(raw);
    if (d.length == 10) return '91$d';
    return d;
  }

  @override
  Widget build(BuildContext context) {
    final String status = '${item['status']}';
    final String customerName = '${item['customer_name'] ?? ''}'.trim();
    final String customerPhone = '${item['customer_phone'] ?? ''}'.trim();
    final String vehicleNo = '${item['vehicle_number'] ?? ''}'.trim();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          InkWell(
            onTap: () => showApiImage(context, '${item['image_url']}', '${item['label']}'),
            borderRadius: BorderRadius.circular(8),
            child: Container(
              width: 96,
              height: 72,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(color: const Color(0xFFF2F4F7), borderRadius: BorderRadius.circular(8)),
              child: ApiImage('${item['image_url']}', width: 96, height: 72),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    Text(text(item['label']), style: const TextStyle(fontWeight: FontWeight.w700)),
                    Pill(_uploadTone(status)),
                  ],
                ),
                if (customerName.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      'Customer: $customerName${vehicleNo.isNotEmpty ? ' · $vehicleNo' : ''}${customerPhone.isNotEmpty ? ' · $customerPhone' : ''}',
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                    ),
                  )
                else if (subtitle != null)
                  Text(subtitle!, style: const TextStyle(color: kMuted, fontSize: 13)),
                Text(
                  'Uploaded ${formatDateTime(item['created_at'])} · ${((num.tryParse('${item['size_bytes']}') ?? 0) / 1024).round()} KB'
                  '${item['reviewed_by_name'] != null ? ' · ${humanize(status)} by ${item['reviewed_by_name']}' : ''}',
                  style: const TextStyle(color: kMuted, fontSize: 12),
                ),
                if ('${item['review_note'] ?? ''}'.isNotEmpty) Text('Note: ${item['review_note']}', style: const TextStyle(fontSize: 12)),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: <Widget>[
                    if (status != 'verified')
                      TextButton.icon(
                        onPressed: () async {
                          if (await reviewUpload(context, item, 'verified')) onChanged();
                        },
                        icon: const Icon(Icons.check_circle_outline, size: 18),
                        label: const Text('Verify'),
                      ),
                    if (status != 'rejected')
                      TextButton.icon(
                        onPressed: () async {
                          if (await reviewUpload(context, item, 'rejected')) onChanged();
                        },
                        icon: const Icon(Icons.cancel_outlined, size: 18),
                        label: const Text('Reject'),
                      ),
                    if (_digits(customerPhone).isNotEmpty) ...<Widget>[
                      TextButton.icon(
                        onPressed: () => launchUrl(Uri.parse('tel:${_digits(customerPhone)}'), mode: LaunchMode.externalApplication),
                        icon: const Icon(Icons.call_outlined, size: 18),
                        label: const Text('Call'),
                      ),
                      TextButton.icon(
                        style: TextButton.styleFrom(foregroundColor: const Color(0xFF15803D)),
                        onPressed: () => launchUrl(Uri.parse('https://wa.me/${_waNumber(customerPhone)}'), mode: LaunchMode.externalApplication),
                        icon: const Icon(Icons.chat_outlined, size: 18),
                        label: const Text('WhatsApp'),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "Vehicle photos" on the admin / staff vehicle page: the C-book and front photo the customer uploaded.
class VehicleUploadsReview extends StatelessWidget {
  const VehicleUploadsReview({super.key, required this.vehicleId});
  final String vehicleId;

  @override
  Widget build(BuildContext context) {
    return Loader<List<Json>>(
      load: () => ApiClient.instance.items('/api/vehicles/$vehicleId/uploads'),
      builder: (BuildContext context, List<Json> items, Future<void> Function() reload) => items.isEmpty
          ? const Text('The customer has not uploaded the C-book yet.', style: TextStyle(color: kMuted))
          : Column(children: <Widget>[for (final Json item in items) UploadReviewTile(item: item, onChanged: reload)]),
    );
  }
}

/// "Photo checks": C-book and vehicle photos waiting for review (staff see their vehicles only).
class PhotoChecksPage extends StatefulWidget {
  const PhotoChecksPage({super.key, required this.account});
  final Account account;

  @override
  State<PhotoChecksPage> createState() => _PhotoChecksPageState();
}

class _PhotoChecksPageState extends State<PhotoChecksPage> {
  String _status = 'pending';

  @override
  Widget build(BuildContext context) {
    return Loader<List<Json>>(
      reloadKey: _status,
      load: () => ApiClient.instance.items('/api/vehicle-uploads', query: <String, String>{'status': _status}),
      builder: (BuildContext context, List<Json> items, Future<void> Function() reload) => PageBody(
        children: <Widget>[
          const PageTitle('Uploads verify', subtitle: 'C-book (RC book) photos customers uploaded. Needed for PUC and road tax renewals.'),
          Wrap(
            spacing: 8,
            children: <Widget>[
              for (final (String, String) f in const <(String, String)>[('pending', 'To check'), ('verified', 'Verified'), ('rejected', 'Rejected'), ('all', 'All')])
                ChoiceChip(label: Text(f.$2), selected: _status == f.$1, onSelected: (_) => setState(() => _status = f.$1)),
            ],
          ),
          const SizedBox(height: 12),
          Panel(
            title: '${items.length} photo${items.length == 1 ? '' : 's'}',
            child: items.isEmpty
                ? const EmptyState('Nothing here.', icon: Icons.photo_library_outlined)
                : Column(
                    children: <Widget>[
                      for (final Json item in items)
                        UploadReviewTile(
                          item: item,
                          onChanged: reload,
                          subtitle: '${text(item['vehicle_number'])} · ${text(item['customer_name'])} · ${text(item['customer_phone'])}',
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

/// The customer's own driving licence on the admin / staff customer page: details, photo, signature and the DL Card (Govt Format).
class CustomerLicencePanel extends StatelessWidget {
  const CustomerLicencePanel({super.key, required this.customerId});
  final String customerId;

  Future<void> _openCard(BuildContext context) async {
    try {
      final Json link = asMap(await ApiClient.instance.post('/api/download-links', <String, dynamic>{'kind': 'my_licence', 'customer_id': customerId}));
      await launchUrl(ApiClient.instance.uri('${link['path']}'), mode: LaunchMode.externalApplication, webOnlyWindowName: '_blank');
    } on ApiException catch (error) {
      if (context.mounted) showMessage(context, error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Panel(
      title: 'Driving licence',
      subtitle: 'The customer adds this in the app (My driving licence). It is not tied to a vehicle.',
      child: Loader<Json>(
        load: () => ApiClient.instance.getMap('/api/customers/$customerId/licence'),
        builder: (BuildContext context, Json data, Future<void> Function() reload) {
          final Json l = asMap(data['licence']);
          if ('${l['driving_license'] ?? ''}'.isEmpty && l['photo_url'] == null) {
            return const Text('No licence added yet.', style: TextStyle(color: kMuted));
          }
          return Wrap(
            spacing: 16,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.start,
            children: <Widget>[
              if (l['photo_url'] != null)
                InkWell(
                  onTap: () => showApiImage(context, '${l['photo_url']}', 'Passport-size photo'),
                  child: ApiImage('${l['photo_url']}', width: 84, height: 108, fit: BoxFit.contain),
                ),
              SizedBox(
                width: 520,
                child: Wrap(
                  children: <Widget>[
                    Field('Licence number', text(l['driving_license'])),
                    Field('Name on licence', text(l['holder_name'])),
                    Field('Date of birth', formatDate(l['date_of_birth'])),
                    Field('Vahan', l['verified_at'] == null ? 'Not verified' : 'Verified ${formatDate(l['verified_at'])}'),
                    Field('LMV / MCWG until', formatDate(l['lmv_mcmg_valid_until'])),
                    Field('TRANS until', formatDate(l['transport_valid_until'])),
                    if ('${l['licence_classes'] ?? ''}'.isNotEmpty) Field('Classes', text(l['licence_classes'])),
                    if ('${l['licence_status'] ?? ''}'.isNotEmpty) Field('Status', text(l['licence_status'])),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  if (l['signature_url'] != null) ...<Widget>[
                    ApiImage('${l['signature_url']}', width: 160, height: 56, fit: BoxFit.contain),
                    const Text('Signature', style: TextStyle(color: kMuted, fontSize: 12)),
                    const SizedBox(height: 8),
                  ],
                  if ('${l['driving_license'] ?? ''}'.isNotEmpty)
                    OutlinedButton.icon(onPressed: () => _openCard(context), icon: const Icon(Icons.badge_outlined), label: const Text('DL Card (Govt Format)')),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
