import 'package:material_ui/material_ui.dart' hide Text;

import '../core/api.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/image_upload.dart';
import '../core/widgets.dart';
import 'ui.dart';

/// Photos a customer uploads for a vehicle. JMR staff verify them.
const List<(String, String, String)> kVehicleUploads = <(String, String, String)>[
  ('rc_book', 'C-book (RC book)', 'A clear photo of the RC book page with the vehicle and owner details.'),
];

/// Photos each renewal needs before payment (same rule as the server).
const Map<String, List<String>> kRenewalUploads = <String, List<String>>{
  'PUC certificate': <String>['rc_book'],
  'Road tax': <String>['rc_book'],
};

String uploadLabel(String kind) => kVehicleUploads.firstWhere(((String, String, String) u) => u.$1 == kind, orElse: () => (kind, kind, '')).$2;

Future<List<Json>> loadVehicleUploads(String vehicleId) => ApiClient.instance.items('/api/customer/vehicles/$vehicleId/uploads');

/// Uploads one photo; returns true when saved.
Future<bool> uploadVehiclePhoto(BuildContext context, String vehicleId, String kind) async {
  final String? image = await pickImageBase64(context, ImageSize.document, title: uploadLabel(kind));
  if (image == null || !context.mounted) return false;
  return runAction(
    context,
    () => ApiClient.instance.post('/api/customer/vehicles/$vehicleId/uploads', <String, dynamic>{'kind': kind, 'image': image}),
    success: '${uploadLabel(kind)} uploaded. Our team will check it.',
  );
}

/// C-book status for every vehicle: (vehicle_id, vehicle_number, maker_model, upload or null).
Future<List<Json>> loadCBooks() => ApiClient.instance.items('/api/customer/cbooks');

/// Status of one vehicle's C-book: verified, pending, rejected, or null when not uploaded.
String? cbookStatus(Json row) {
  final Json up = asMap(row['upload']);
  return up.isEmpty ? null : '${up['status']}';
}

/// C-book card on Home: how many vehicles have a verified C-book, and a button to upload or view.
class CBookHomeCard extends StatelessWidget {
  const CBookHomeCard({super.key, required this.items, required this.onOpen});
  final List<Json> items;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final int total = items.length;
    final int verified = items.where((Json r) => cbookStatus(r) == 'verified').length;
    final int checking = items.where((Json r) => cbookStatus(r) == 'pending').length;
    final int needed = total - verified - checking;
    final String line = verified == total
        ? 'Verified for ${total == 1 ? 'your vehicle' : 'all $total vehicles'}. Tap to view anytime.'
        : <String>[
            if (verified > 0) '$verified verified',
            if (checking > 0) '$checking being checked',
            if (needed > 0) '$needed to upload',
          ].join(' · ');
    return SoftCard(
      onTap: onOpen,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: <Color>[Color(0xFF2E90FA), Color(0xFF1849A9)]),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(Icons.menu_book_outlined, color: Colors.white),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Text('C-book (RC book)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                    Text(line, style: const TextStyle(color: kMuted, fontSize: 12.5)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: const Color(0xFF1570EF), padding: const EdgeInsets.symmetric(horizontal: 16)),
                onPressed: onOpen,
                child: Text(needed > 0 ? 'Upload' : 'View'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          for (final Json r in items.take(3))
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                children: <Widget>[
                  const Icon(Icons.directions_car_outlined, size: 18, color: kMuted),
                  const SizedBox(width: 8),
                  Expanded(child: Text(text(r['vehicle_number']), style: const TextStyle(fontWeight: FontWeight.w600))),
                  Pill(cbookTone(cbookStatus(r))),
                ],
              ),
            ),
          if (items.length > 3)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('+ ${items.length - 3} more', style: const TextStyle(color: kMuted, fontSize: 12)),
            ),
        ],
      ),
    );
  }
}

Tone cbookTone(String? status) => switch (status) {
  'verified' => Tone.good('Verified'),
  'rejected' => Tone.bad('Upload again'),
  'pending' => Tone.info('Checking'),
  _ => Tone.warn('Not uploaded'),
};

/// C-book screen: upload each vehicle's C-book, see JMR's verification, and open the verified copy.
class CBookScreen extends StatefulWidget {
  const CBookScreen({super.key});

  @override
  State<CBookScreen> createState() => _CBookScreenState();
}

class _CBookScreenState extends State<CBookScreen> {
  int _reload = 0;

  Future<void> _upload(Json row) async {
    if (await uploadVehiclePhoto(context, '${row['vehicle_id']}', 'rc_book') && mounted) setState(() => _reload++);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: redAppBar('C-book (RC book)'),
      body: Loader<List<Json>>(
        reloadKey: _reload,
        load: loadCBooks,
        builder: (BuildContext context, List<Json> items, Future<void> Function() reload) {
          if (items.isEmpty) {
            return ListView(children: const <Widget>[EmptyState('Add a vehicle first. Then upload its C-book here.', icon: Icons.menu_book_outlined)]);
          }
          return PageBody(
            maxWidth: 680,
            children: <Widget>[
              const SoftCard(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Icon(Icons.verified_user_outlined, color: Color(0xFF1570EF)),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Upload a clear photo of the RC book page with the vehicle and owner details. '
                        'Our team verifies it, and it stays here for you to open anytime. '
                        'PUC and road tax renewals need a verified or uploaded C-book.',
                        style: TextStyle(fontSize: 13, height: 1.4),
                      ),
                    ),
                  ],
                ),
              ),
              for (final Json r in items) _CBookTile(row: r, onUpload: () => _upload(r)),
            ],
          );
        },
      ),
    );
  }
}

class _CBookTile extends StatelessWidget {
  const _CBookTile({required this.row, required this.onUpload});
  final Json row;
  final VoidCallback onUpload;

  @override
  Widget build(BuildContext context) {
    final Json up = asMap(row['upload']);
    final String? status = cbookStatus(row);
    final String number = text(row['vehicle_number']);
    final String model = '${row['maker_model'] ?? ''}'.trim();
    final String note = '${up['review_note'] ?? ''}'.trim();
    final String message = switch (status) {
      'verified' => up['reviewed_at'] != null ? 'Verified by JMR on ${formatDate(up['reviewed_at'])}' : 'Verified by JMR',
      'pending' => 'Uploaded ${formatDate(up['created_at'])}. Our team is checking it.',
      'rejected' => note.isNotEmpty ? 'JMR: $note' : 'Please upload a clearer photo.',
      _ => 'Not uploaded yet.',
    };
    return SoftCard(
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          InkWell(
            onTap: up.isEmpty ? onUpload : () => showApiImage(context, '${up['image_url']}', 'C-book · $number'),
            borderRadius: BorderRadius.circular(10),
            child: Container(
              width: 76,
              height: 96,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: const Color(0xFFF2F4F7),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFEAECF0)),
              ),
              child: up.isEmpty ? const Icon(Icons.add_a_photo_outlined, color: kMuted) : ApiImage('${up['image_url']}', width: 76, height: 96),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(child: Text(number, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
                    Pill(cbookTone(status)),
                  ],
                ),
                if (model.isNotEmpty) Text(model, style: const TextStyle(color: kMuted, fontSize: 12.5)),
                const SizedBox(height: 6),
                Text(
                  message,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: status == 'rejected' ? const Color(0xFFB42318) : (status == 'verified' ? const Color(0xFF067647) : kMuted),
                    fontWeight: status == 'verified' ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: <Widget>[
                    if (up.isNotEmpty)
                      FilledButton.tonalIcon(
                        onPressed: () => showApiImage(context, '${up['image_url']}', 'C-book · $number'),
                        icon: const Icon(Icons.visibility_outlined, size: 18),
                        label: const Text('View'),
                      ),
                    if (status == null || status == 'rejected')
                      FilledButton.icon(
                        onPressed: onUpload,
                        icon: const Icon(Icons.upload_outlined, size: 18),
                        label: Text(up.isEmpty ? 'Upload' : 'Upload again'),
                      )
                    else
                      TextButton(onPressed: onUpload, child: const Text('Replace')),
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

/// Before paying for PUC or road tax: makes sure the C-book (and for PUC the front photo) are uploaded.
/// Shows what is missing with upload buttons. Returns true when nothing is missing any more.
Future<bool> ensureRenewalUploads(BuildContext context, String vehicleId, List<String> documents) async {
  final Set<String> needed = <String>{for (final String d in documents) ...?kRenewalUploads[d]};
  if (needed.isEmpty) return true;
  List<String> missing() => needed.toList();
  try {
    final List<Json> have = await loadVehicleUploads(vehicleId);
    needed.removeWhere((String k) => have.any((Json x) => x['kind'] == k && x['status'] != 'rejected'));
  } on ApiException catch (error) {
    if (context.mounted) showMessage(context, error.message);
    return false;
  }
  if (needed.isEmpty || !context.mounted) return needed.isEmpty;
  final bool? ok = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    builder: (BuildContext sheet) => StatefulBuilder(
      builder: (BuildContext context, StateSetter setSheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const Text('Upload before renewing', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(
                '${documents.where((String d) => kRenewalUploads.containsKey(d)).join(' and ')} renewal needs these photos. Our team verifies them.',
                style: const TextStyle(color: kMuted, fontSize: 13),
              ),
              const SizedBox(height: 12),
              for (final String kind in missing())
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.add_a_photo_outlined, color: kBrand),
                  title: Text(uploadLabel(kind), style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(kVehicleUploads.firstWhere(((String, String, String) u) => u.$1 == kind).$3, style: const TextStyle(fontSize: 12)),
                  trailing: FilledButton.tonal(
                    onPressed: () async {
                      if (await uploadVehiclePhoto(context, vehicleId, kind)) {
                        setSheet(() => needed.remove(kind));
                        if (needed.isEmpty && sheet.mounted) Navigator.of(sheet).pop(true);
                      }
                    },
                    child: const Text('Upload'),
                  ),
                ),
              const SizedBox(height: 8),
              OutlinedButton(onPressed: () => Navigator.of(sheet).pop(false), child: const Text('Later')),
            ],
          ),
        ),
      ),
    ),
  );
  return ok == true;
}
