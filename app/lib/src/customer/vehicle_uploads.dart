import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/image_upload.dart';
import '../core/widgets.dart';
import 'ui.dart';

/// Photos a customer uploads for a vehicle. JMR staff verify them.
const List<(String, String, String)> kVehicleUploads = <(String, String, String)>[
  ('rc_book', 'C-book (RC book)', 'A clear photo of the RC book page with the vehicle and owner details.'),
  ('vehicle_front', 'Vehicle front photo', 'The front of the vehicle with the number plate readable.'),
];

/// Photos each renewal needs before payment (same rule as the server).
const Map<String, List<String>> kRenewalUploads = <String, List<String>>{
  'PUC certificate': <String>['rc_book', 'vehicle_front'],
  'Road tax': <String>['rc_book'],
};

String uploadLabel(String kind) => kVehicleUploads.firstWhere(((String, String, String) u) => u.$1 == kind, orElse: () => (kind, kind, '')).$2;

Tone uploadTone(String? status) => switch (status) {
  'verified' => Tone.good('Verified'),
  'rejected' => Tone.bad('Upload again'),
  'pending' => Tone.info('Checking'),
  _ => Tone.neutral('Not uploaded'),
};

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

/// "Vehicle photos" card on the vehicle page: C-book and front photo with their review status.
class VehicleUploadsCard extends StatefulWidget {
  const VehicleUploadsCard({super.key, required this.vehicleId});
  final String vehicleId;

  @override
  State<VehicleUploadsCard> createState() => _VehicleUploadsCardState();
}

class _VehicleUploadsCardState extends State<VehicleUploadsCard> {
  late Future<List<Json>> _items = loadVehicleUploads(widget.vehicleId);

  void _reload() => setState(() => _items = loadVehicleUploads(widget.vehicleId));

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      child: FutureBuilder<List<Json>>(
        future: _items,
        builder: (BuildContext context, AsyncSnapshot<List<Json>> snap) {
          final List<Json> items = snap.data ?? <Json>[];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const Text('Needed for PUC (C-book and front photo) and road tax (C-book) renewals.', style: TextStyle(color: kMuted, fontSize: 13)),
              const SizedBox(height: 8),
              if (snap.connectionState != ConnectionState.done && !snap.hasData)
                const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator()))
              else
                for (final (String, String, String) u in kVehicleUploads)
                  _tile(u, items.where((Json x) => x['kind'] == u.$1).firstOrNull),
            ],
          );
        },
      ),
    );
  }

  Widget _tile((String, String, String) u, Json? item) {
    final String? status = item == null ? null : '${item['status']}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          InkWell(
            onTap: item == null ? null : () => showApiImage(context, '${item['image_url']}', u.$2),
            borderRadius: BorderRadius.circular(8),
            child: Container(
              width: 64,
              height: 64,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(color: const Color(0xFFF2F4F7), borderRadius: BorderRadius.circular(8)),
              child: item == null ? const Icon(Icons.add_a_photo_outlined, color: kMuted) : ApiImage('${item['image_url']}', width: 64, height: 64),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(child: Text(u.$2, style: const TextStyle(fontWeight: FontWeight.w700))),
                    Pill(uploadTone(status)),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  status == 'rejected' && '${item?['review_note'] ?? ''}'.isNotEmpty ? 'JMR: ${item!['review_note']}' : u.$3,
                  style: TextStyle(fontSize: 12, color: status == 'rejected' ? const Color(0xFFB42318) : kMuted),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    style: TextButton.styleFrom(padding: EdgeInsets.zero, visualDensity: VisualDensity.compact),
                    onPressed: () async {
                      if (await uploadVehiclePhoto(context, widget.vehicleId, u.$1) && mounted) _reload();
                    },
                    icon: const Icon(Icons.upload_outlined, size: 18),
                    label: Text(item == null ? 'Upload JPG' : 'Replace'),
                  ),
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
