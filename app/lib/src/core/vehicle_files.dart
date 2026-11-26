import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'downloads.dart';
import 'format.dart';
import 'widgets.dart';

/// Scanned copies kept for one vehicle (RC copy, insurance policy, PUC...): open, upload and delete.
/// Customers can delete only what they uploaded; admin and staff ([canDeleteAll]) can delete any file.
class VehicleFiles extends StatefulWidget {
  const VehicleFiles({super.key, required this.vehicleId, this.vehicleNumber = '', this.canDeleteAll = false, this.allowUpload = true});
  final String vehicleId;
  final String vehicleNumber;
  final bool canDeleteAll;
  final bool allowUpload;

  @override
  State<VehicleFiles> createState() => _VehicleFilesState();
}

class _VehicleFilesState extends State<VehicleFiles> {
  int _reload = 0;
  bool _busy = false;

  static String? _mimeOf(Uint8List b) {
    if (b.length > 5 && String.fromCharCodes(b.sublist(0, 5)) == '%PDF-') return 'application/pdf';
    if (b.length > 8 && b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) return 'image/png';
    if (b.length > 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) return 'image/jpeg';
    if (b.length > 12 && String.fromCharCodes(b.sublist(0, 4)) == 'RIFF' && String.fromCharCodes(b.sublist(8, 12)) == 'WEBP') return 'image/webp';
    return null;
  }

  Future<void> _upload(List<String> types) async {
    String type = types.first;
    final bool? go = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => StatefulBuilder(
        builder: (BuildContext ctx, StateSetter setLocal) => AlertDialog(
          title: Text(widget.vehicleNumber.isEmpty ? 'Upload a document' : 'Upload a document for ${widget.vehicleNumber}'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Select<String>(
                  label: 'What is it?',
                  value: type,
                  items: types.map((String t) => (t, t)).toList(),
                  onChanged: (String? v) => setLocal(() => type = v ?? type),
                ),
                const SizedBox(height: 8),
                const Text('PDF or photo (JPG, PNG, WebP), up to 5 MB.', style: TextStyle(color: kMuted, fontSize: 12)),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
            FilledButton.icon(onPressed: () => Navigator.of(ctx).pop(true), icon: const Icon(Icons.attach_file), label: const Text('Choose file')),
          ],
        ),
      ),
    );
    if (go != true || !mounted) return;
    final PlatformFile? file = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: <String>['pdf', 'jpg', 'jpeg', 'png', 'webp']);
    if (file == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final Uint8List bytes = await file.readAsBytes();
      final String? mime = _mimeOf(bytes);
      if (mime == null) throw ApiException('Choose a PDF, JPG, PNG or WebP file.', 400);
      if (bytes.length > 5 * 1024 * 1024) throw ApiException('That file is larger than 5 MB.', 400);
      await ApiClient.instance.post('/api/vehicles/${widget.vehicleId}/documents', <String, dynamic>{
        'document_type': type,
        'file_name': file.name,
        'data_url': 'data:$mime;base64,${base64Encode(bytes)}',
      });
      if (mounted) {
        showMessage(context, '$type uploaded.');
        setState(() => _reload++);
      }
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(Json d) async {
    if (!await confirm(context, 'Delete this document?', '${text(d['document_type'])} · ${text(d['file_name'])}', action: 'Delete', destructive: true)) return;
    if (!mounted) return;
    final bool ok = await runAction(context, () => ApiClient.instance.delete('/api/vehicle-documents/${d['id']}'), success: 'Document deleted.');
    if (ok && mounted) setState(() => _reload++);
  }

  @override
  Widget build(BuildContext context) {
    return Loader<Json>(
      reloadKey: _reload,
      load: () => ApiClient.instance.getMap('/api/vehicles/${widget.vehicleId}/documents'),
      builder: (BuildContext context, Json data, Future<void> Function() reload) {
        final List<Json> items = asMaps(data['items']);
        final List<String> types = (data['types'] as List<dynamic>? ?? <dynamic>['Other']).map((dynamic t) => '$t').toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (items.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text('No documents uploaded yet.', style: TextStyle(color: kMuted)),
              )
            else
              for (final Json d in items)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon('${d['mime_type']}' == 'application/pdf' ? Icons.picture_as_pdf_outlined : Icons.image_outlined, color: kBrand),
                  title: Text(text(d['document_type']), style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(
                    '${text(d['file_name'])} · ${formatDate(d['created_at'])}'
                    '${d['mine'] == true ? ' · added by you' : (d['uploader_role'] == 'customer' ? ' · added by the owner' : ' · added by JMR')}',
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      IconButton(
                        tooltip: 'Open',
                        icon: const Icon(Icons.open_in_new),
                        onPressed: () => openSecureDownload(context, documentId: '${d['id']}'),
                      ),
                      if (widget.canDeleteAll || d['mine'] == true)
                        IconButton(tooltip: 'Delete', icon: const Icon(Icons.delete_outline), onPressed: () => _delete(d)),
                    ],
                  ),
                ),
            if (widget.allowUpload)
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : () => _upload(types),
                  icon: const Icon(Icons.upload_file_outlined),
                  label: Text(_busy ? 'Uploading...' : 'Upload a document'),
                ),
              ),
          ],
        );
      },
    );
  }
}
