import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';

import '../core/ads.dart';
import '../core/api.dart';
import '../core/downloads.dart';
import '../core/format.dart';
import '../core/widgets.dart';

// ------------------------------------------------------------------ Payments

class PaymentsAdminPage extends StatefulWidget {
  const PaymentsAdminPage({super.key, this.initialStatus = 'pending'});
  final String initialStatus;

  @override
  State<PaymentsAdminPage> createState() => _PaymentsAdminPageState();
}

class _PaymentsAdminPageState extends State<PaymentsAdminPage> {
  late String _status = widget.initialStatus;
  int _reload = 0;

  Future<void> _review(Json p, String action) async {
    String reason = '';
    if (action == 'reject') {
      final String? value = await promptText(context, 'Reject payment ${text(p['reference'])}', label: 'Reason shown to the customer', lines: 2);
      if (value == null) return;
      reason = value;
    } else if (!await confirm(
      context,
      'Approve payment?',
      '${formatMoney(p['amount'])} from ${text(p['customer_name'])} with reference ${text(p['manual_utr'])}. Check that the money arrived first.',
      action: 'Approve',
    )) {
      return;
    }
    if (!mounted) return;
    final bool ok = await runAction(
      context,
      () => ApiClient.instance.patch('/api/payments/${p['id']}/review', <String, dynamic>{'action': action, 'reason': reason}),
      success: action == 'approve' ? 'Payment approved.' : 'Payment rejected.',
    );
    if (ok) setState(() => _reload++);
  }

  Future<void> _refresh(Json p) async {
    final bool ok = await runAction(context, () async {
      final Json r = asMap(await ApiClient.instance.post('/api/payments/${p['id']}/refresh'));
      if (mounted) showMessage(context, 'Provider says: ${humanize('${r['status']}')}');
    });
    if (ok) setState(() => _reload++);
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(width: 150, child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600, color: kMuted))),
          Expanded(child: SelectableText(value, style: const TextStyle(fontWeight: FontWeight.w500))),
        ],
      ),
    );
  }

  Future<void> _showDetails(Json p) async {
    final bool reviewable = p['payment_type'] == 'manual' && p['status'] == 'pending';
    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Row(
          children: <Widget>[
            const Icon(Icons.receipt_long, color: kBrand),
            const SizedBox(width: 8),
            Expanded(child: Text('Payment ${text(p['reference'])}', overflow: TextOverflow.ellipsis)),
          ],
        ),
        content: SizedBox(
          width: 580,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _infoRow('Customer', text(p['customer_name'])),
                if ('${p['customer_email'] ?? ''}'.isNotEmpty) _infoRow('Customer Email', text(p['customer_email'])),
                _infoRow('Vehicle', text(p['vehicle_number'])),
                _infoRow('Amount', formatMoney(p['amount'])),
                _infoRow('Payment Type', humanize('${p['payment_type'] ?? ''}')),
                _infoRow('Status', humanize('${p['status'] ?? ''}')),
                if ('${p['manual_utr'] ?? ''}'.isNotEmpty) _infoRow('UTR / Transaction ID', text(p['manual_utr'])),
                _infoRow('Date', formatDate(p['created_at'])),
                const SizedBox(height: 16),
                if (p['has_proof'] == true) ...<Widget>[
                  const Text('Payment Proof Screenshot:', style: TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  Container(
                    height: 280,
                    decoration: BoxDecoration(
                      border: Border.all(color: const Color(0xFFE5E7EB)),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: FutureBuilder<Uint8List>(
                      future: ApiClient.instance.getBytes('/api/payments/${p['id']}/proof'),
                      builder: (BuildContext _, AsyncSnapshot<Uint8List> snap) {
                        if (snap.hasError) return const Center(child: Text('Could not load proof screenshot.'));
                        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                        return InteractiveViewer(child: Image.memory(snap.data!, fit: BoxFit.contain));
                      },
                    ),
                  ),
                ] else if (p['payment_type'] == 'manual')
                  const Text('No screenshot attached.', style: TextStyle(color: kMuted, fontStyle: FontStyle.italic)),
              ],
            ),
          ),
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Close')),
          if (reviewable) ...<Widget>[
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFFB42318)),
              icon: const Icon(Icons.cancel_outlined, size: 16),
              label: const Text('Reject'),
              onPressed: () {
                Navigator.of(ctx).pop();
                _review(p, 'reject');
              },
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF067647)),
              icon: const Icon(Icons.check_circle_outline, size: 16),
              label: const Text('Approve Payment'),
              onPressed: () {
                Navigator.of(ctx).pop();
                _review(p, 'approve');
              },
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Loader<List<Json>>(
      reloadKey: '$_status|$_reload',
      load: () => ApiClient.instance.items('/api/payments', query: <String, String>{if (_status.isNotEmpty) 'status': _status}),
      builder: (BuildContext context, List<Json> items, Future<void> Function() reload) => PageBody(
        children: <Widget>[
          const PageTitle('Payments', subtitle: 'Review manual payment proofs and see online payments.'),
          Panel(
            title: '${items.length} payment${items.length == 1 ? '' : 's'}',
            actions: <Widget>[
              OutlinedButton.icon(
                onPressed: () => openExternal(context, ApiClient.instance.uri('/api/transactions/export')),
                icon: const Icon(Icons.download_outlined),
                label: const Text('Export CSV'),
              ),
              const SizedBox(width: 8),
              SegmentedButton<String>(
                segments: const <ButtonSegment<String>>[
                  ButtonSegment<String>(value: 'pending', label: Text('To review')),
                  ButtonSegment<String>(value: 'success', label: Text('Approved')),
                  ButtonSegment<String>(value: 'rejected', label: Text('Rejected')),
                  ButtonSegment<String>(value: '', label: Text('All')),
                ],
                selected: <String>{_status},
                onSelectionChanged: (Set<String> v) => setState(() => _status = v.first),
              ),
            ],
            child: items.isEmpty
                ? const EmptyState('No payments here.', icon: Icons.receipt_long_outlined)
                : RecordTable(
                    onTap: (int i) => _showDetails(items[i]),
                    columns: const <String>['Date', 'Reference', 'Customer', 'Vehicle', 'Type', 'Amount', 'UTR', 'Status', 'Actions'],
                    rows: items.map((Json p) {
                      final bool reviewable = p['payment_type'] == 'manual' && p['status'] == 'pending';
                      return <Widget>[
                        Text(formatDate(p['created_at'])),
                        SelectableText(text(p['reference'])),
                        Text(text(p['customer_name'])),
                        Text(text(p['vehicle_number'])),
                        Text(humanize('${p['payment_type'] ?? ''}')),
                        Text(formatMoney(p['amount']), style: const TextStyle(fontWeight: FontWeight.w700)),
                        SelectableText(text(p['manual_utr'])),
                        Pill(statusTone(p['status'])),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            if (p['has_proof'] == true)
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                  visualDensity: VisualDensity.compact,
                                ),
                                icon: const Icon(Icons.receipt_outlined, size: 14),
                                label: const Text('Proof', style: TextStyle(fontSize: 12)),
                                onPressed: () => _showDetails(p),
                              ),
                            if (p['payment_type'] == 'online' && p['status'] == 'pending')
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                  visualDensity: VisualDensity.compact,
                                ),
                                icon: const Icon(Icons.refresh, size: 14),
                                label: const Text('Check', style: TextStyle(fontSize: 12)),
                                onPressed: () => _refresh(p),
                              ),
                            if (p['status'] == 'success')
                              IconButton(
                                tooltip: 'Receipt PDF',
                                icon: const Icon(Icons.picture_as_pdf_outlined, color: kBrand),
                                onPressed: () => openSecureDownload(context, transactionId: '${p['id']}'),
                              ),
                            if (reviewable) ...<Widget>[
                              const SizedBox(width: 4),
                              FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xFF067647),
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                  visualDensity: VisualDensity.compact,
                                ),
                                icon: const Icon(Icons.check, size: 14),
                                label: const Text('Approve', style: TextStyle(fontSize: 12)),
                                onPressed: () => _review(p, 'approve'),
                              ),
                              const SizedBox(width: 4),
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFFB42318),
                                  side: const BorderSide(color: Color(0xFFB42318)),
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                  visualDensity: VisualDensity.compact,
                                ),
                                icon: const Icon(Icons.close, size: 14),
                                label: const Text('Reject', style: TextStyle(fontSize: 12)),
                                onPressed: () => _review(p, 'reject'),
                              ),
                            ],
                          ],
                        ),
                      ];
                    }).toList(),
                  ),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ Ads (promotions)

const List<(String, String)> _placements = <(String, String)>[('banner', 'Banner slider'), ('floating', 'Floating ad'), ('fullscreen', 'Full-screen ad')];
const List<(String, String)> _frequencies = <(String, String)>[
  ('session', 'Once each time the app is opened'),
  ('daily', 'Once a day'),
  ('always', 'Every time the home screen opens'),
];
const List<(int, String)> _closeDelays = <(int, String)>[(0, 'Close right away'), (3, 'After 3 seconds'), (5, 'After 5 seconds'), (10, 'After 10 seconds')];

String _placementLabel(dynamic value) => _placements.firstWhere(((String, String) p) => p.$1 == '$value', orElse: () => ('', humanize('${value ?? ''}'))).$2;

/// Admin → Ads: banner slider, floating ad and full-screen (image or video) ad.
class PromotionsPage extends StatefulWidget {
  const PromotionsPage({super.key});

  @override
  State<PromotionsPage> createState() => _PromotionsPageState();
}

class _PromotionsPageState extends State<PromotionsPage> {
  int _reload = 0;
  String _filter = 'all';

  Future<void> _edit([Json? existing]) async {
    final bool? saved = await showDialog<bool>(
      context: context,
      builder: (_) => _PromotionDialog(existing: existing),
    );
    if (saved == true) {
      setState(() => _reload++);
      if (mounted) showMessage(context, existing == null ? 'Ad created.' : 'Ad updated.');
    }
  }

  Future<void> _status(Json p, String status) async {
    final bool ok = await runAction(
      context,
      () => ApiClient.instance.patch('/api/promotions/${p['id']}/status', <String, dynamic>{'status': status}),
      success: 'Ad ${humanize(status).toLowerCase()}.',
    );
    if (ok) setState(() => _reload++);
  }

  Future<void> _delete(Json p) async {
    final bool sure = await confirm(
      context,
      'Delete this ad?',
      '"${text(p['title'])}" and its view and click counts will be removed. This cannot be undone.',
      action: 'Delete',
      destructive: true,
    );
    if (!sure || !mounted) return;
    final bool ok = await runAction(context, () => ApiClient.instance.delete('/api/promotions/${p['id']}'), success: 'Ad deleted.');
    if (ok) setState(() => _reload++);
  }

  Future<void> _preview(Json p) async {
    if (p['placement'] == 'fullscreen') {
      // A short-lived signed link, so paused and scheduled ads (and videos) preview too.
      String url;
      try {
        url = ApiClient.instance.uri('${asMap(await ApiClient.instance.get('/api/promotions/${p['id']}/preview-url'))['url']}').toString();
      } on ApiException catch (error) {
        if (mounted) showMessage(context, error.message);
        return;
      }
      if (!mounted) return;
      await showGeneralDialog<void>(
        context: context,
        barrierDismissible: false,
        barrierLabel: 'Preview',
        barrierColor: Colors.black.withValues(alpha: 0.88),
        pageBuilder: (BuildContext context, Animation<double> _, Animation<double> _) => FullScreenAd(ad: p, preview: true, mediaUrl: url),
      );
      return;
    }
    if (!mounted) return;
    showDialog<void>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(text(p['title'])),
        content: SizedBox(
          width: 480,
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: _AdThumb(ad: p, fit: BoxFit.contain),
          ),
        ),
        actions: <Widget>[TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Loader<List<Json>>(
      reloadKey: _reload,
      load: () => ApiClient.instance.items('/api/promotions'),
      builder: (BuildContext context, List<Json> all, Future<void> Function() reload) {
        final List<Json> items = _filter == 'all' ? all : all.where((Json p) => p['placement'] == _filter).toList();
        return PageBody(
          children: <Widget>[
            const PageTitle(
              'Ads',
              subtitle:
                  'Banner slider on the home pages, a floating ad customers can close, and a full-screen image or video ad. '
                  'Only the newest live floating ad and the newest live full-screen ad are shown.',
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final (String, String) f in <(String, String)>[('all', 'All'), ..._placements])
                    ChoiceChip(label: Text(f.$2), selected: _filter == f.$1, onSelected: (_) => setState(() => _filter = f.$1)),
                ],
              ),
            ),
            Panel(
              title: '${items.length} ad${items.length == 1 ? '' : 's'}',
              actions: <Widget>[FilledButton.icon(onPressed: () => _edit(), icon: const Icon(Icons.add_photo_alternate_outlined), label: const Text('New ad'))],
              child: items.isEmpty
                  ? const EmptyState('No ads here yet.', icon: Icons.campaign_outlined)
                  : RecordTable(
                      columns: const <String>['', 'Title', 'Where', 'Starts', 'Ends', 'Views', 'Clicks', 'Closed', 'Status', ''],
                      rows: items
                          .map(
                            (Json p) => <Widget>[
                              InkWell(
                                onTap: () => _preview(p),
                                child: SizedBox(width: 72, height: 40, child: _AdThumb(ad: p)),
                              ),
                              SizedBox(
                                width: 180,
                                child: Text(
                                  text(p['title']),
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontWeight: FontWeight.w600),
                                ),
                              ),
                              Text('${_placementLabel(p['placement'])}${p['media_type'] == 'video' ? ' · video' : ''}'),
                              Text(formatDate(p['starts_at'])),
                              Text(formatDate(p['ends_at'])),
                              Text(text(p['impressions'])),
                              Text(text(p['clicks'])),
                              Text(text(p['closes'])),
                              Pill(statusTone(p['status'])),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  IconButton(tooltip: 'Preview', onPressed: () => _preview(p), icon: const Icon(Icons.visibility_outlined)),
                                  IconButton(tooltip: 'Edit', onPressed: () => _edit(p), icon: const Icon(Icons.edit_outlined)),
                                  if (p['status'] != 'active' && p['status'] != 'ended')
                                    TextButton(onPressed: () => _status(p, 'active'), child: const Text('Activate')),
                                  if (p['status'] == 'active' || p['status'] == 'scheduled')
                                    TextButton(onPressed: () => _status(p, 'paused'), child: const Text('Pause')),
                                  if (p['status'] != 'ended') TextButton(onPressed: () => _status(p, 'ended'), child: const Text('End')),
                                  IconButton(
                                    tooltip: 'Delete',
                                    onPressed: () => _delete(p),
                                    icon: const Icon(Icons.delete_outline, color: Color(0xFFB42318)),
                                  ),
                                ],
                              ),
                            ],
                          )
                          .toList(),
                    ),
            ),
          ],
        );
      },
    );
  }
}

/// Small preview of an ad's image (loaded with the admin session), or a video icon.
class _AdThumb extends StatelessWidget {
  const _AdThumb({required this.ad, this.fit = BoxFit.cover});
  final Json ad;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final Widget box = Container(
      decoration: BoxDecoration(color: const Color(0xFFF2F4F7), borderRadius: BorderRadius.circular(6)),
      alignment: Alignment.center,
      child: Icon(ad['media_type'] == 'video' ? Icons.play_circle_outline : Icons.image_outlined, color: kMuted),
    );
    if (ad['media_type'] == 'video') return box;
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: FutureBuilder<Uint8List>(
        future: ApiClient.instance.getBytes('${ad['media_url']}'),
        builder: (BuildContext context, AsyncSnapshot<Uint8List> snap) => snap.hasData ? Image.memory(snap.data!, fit: fit) : box,
      ),
    );
  }
}

/// Works out an ad file's type from its first bytes (image or video).
String? adMediaMime(Uint8List b) {
  final String? image = imageMime(b);
  if (image != null) return image;
  if (b.length > 12 && String.fromCharCodes(b.sublist(4, 8)) == 'ftyp') return 'video/mp4';
  if (b.length > 4 && b[0] == 0x1A && b[1] == 0x45 && b[2] == 0xDF && b[3] == 0xA3) return 'video/webm';
  return null;
}

class _PromotionDialog extends StatefulWidget {
  const _PromotionDialog({this.existing});
  final Json? existing;

  @override
  State<_PromotionDialog> createState() => _PromotionDialogState();
}

class _PromotionDialogState extends State<_PromotionDialog> {
  late final Json _e = widget.existing ?? <String, dynamic>{};
  late final TextEditingController _title = TextEditingController(text: '${_e['title'] ?? ''}');
  late final TextEditingController _url = TextEditingController(text: '${_e['target_url'] ?? ''}');
  late String _placement = '${_e['placement'] ?? 'banner'}';
  late String _frequency = '${_e['frequency'] ?? 'session'}';
  late int _delay = int.tryParse('${_e['close_delay_seconds']}') ?? 3;
  late DateTime? _starts = parseDate(_e['starts_at']);
  late DateTime? _ends = parseDate(_e['ends_at']);
  Uint8List? _media;
  String? _mime;
  bool _busy = false;
  String? _error;

  bool get _editing => widget.existing != null;
  bool get _isVideo => _mime != null ? _mime!.startsWith('video/') : (_editing && _e['media_type'] == 'video');

  @override
  void dispose() {
    _title.dispose();
    _url.dispose();
    super.dispose();
  }

  Future<void> _pick({required bool video}) async {
    final XFile? file = video
        ? await ImagePicker().pickVideo(source: ImageSource.gallery, maxDuration: const Duration(seconds: 60))
        : await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 2400, imageQuality: 88);
    if (file == null) return;
    final Uint8List bytes = await file.readAsBytes();
    final String? mime = adMediaMime(bytes);
    setState(() {
      if (mime == null) {
        _error = video ? 'Choose an MP4 or WebM video.' : 'Choose a PNG, JPEG or WebP image.';
      } else if (mime.startsWith('video/') && bytes.length > 25 * 1024 * 1024) {
        _error = 'Videos must be under 25 MB. Shorten or compress it and try again.';
      } else if (mime.startsWith('image/') && bytes.length > 5 * 1024 * 1024) {
        _error = 'Images must be under 5 MB.';
      } else {
        _media = bytes;
        _mime = mime;
        _error = null;
      }
    });
  }

  Future<void> _date(bool start) async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: DateTime.now(),
      firstDate: DateTime.now().subtract(const Duration(days: 1)),
      lastDate: DateTime(2100),
    );
    if (picked != null) setState(() => start ? _starts = picked : _ends = picked);
  }

  Future<void> _save() async {
    if (_media == null && !_editing) {
      setState(() => _error = _placement == 'fullscreen' ? 'Choose an image or video.' : 'Choose an image.');
      return;
    }
    if (_isVideo && _placement != 'fullscreen') {
      setState(() => _error = 'Videos can only be full-screen ads. Choose an image for a banner or floating ad.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final Json body = <String, dynamic>{
        'title': _title.text.trim(),
        'target_url': _url.text.trim(),
        'placement': _placement,
        'frequency': _frequency,
        'close_delay_seconds': _delay,
        'starts_at': _starts?.toUtc().toIso8601String(),
        'ends_at': _ends == null ? null : DateTime(_ends!.year, _ends!.month, _ends!.day, 23, 59, 59).toUtc().toIso8601String(),
        if (_media != null) 'media_data': base64Encode(_media!),
      };
      if (_editing) {
        await ApiClient.instance.patch('/api/promotions/${_e['id']}', body);
      } else {
        await ApiClient.instance.post('/api/promotions', body);
      }
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String get _hint => switch (_placement) {
    'floating' => 'A small card in the bottom corner of the app. Customers can close it. 16:9 images work best.',
    'fullscreen' => 'Covers the whole screen when the app opens. Use a portrait image (9:16) or an MP4 video under 25 MB.',
    _ => 'Slides on the public home page and the customer Home screen. 16:9 images work best.',
  };

  @override
  Widget build(BuildContext context) {
    final String size = _media == null ? '' : ' (${(_media!.length / (1024 * 1024)).toStringAsFixed(1)} MB)';
    return AlertDialog(
      title: Text(_editing ? 'Edit ad' : 'New ad'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (_error != null) Notice(_error!),
              Select<String>(
                label: 'Where it shows',
                value: _placement,
                items: _placements,
                onChanged: (String? v) => setState(() => _placement = v ?? 'banner'),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 12),
                child: Text(_hint, style: const TextStyle(color: kMuted, fontSize: 12)),
              ),
              TextField(controller: _title, decoration: inputStyle('Title')),
              const SizedBox(height: 12),
              TextField(controller: _url, decoration: inputStyle('Link (https://... or /vehicle-status, optional)')),
              const SizedBox(height: 12),
              if (_placement == 'fullscreen') ...<Widget>[
                Select<String>(
                  label: 'How often',
                  value: _frequency,
                  items: _frequencies,
                  onChanged: (String? v) => setState(() => _frequency = v ?? 'session'),
                ),
                const SizedBox(height: 12),
                Select<int>(label: 'Close button', value: _delay, items: _closeDelays, onChanged: (int? v) => setState(() => _delay = v ?? 3)),
                const SizedBox(height: 12),
              ],
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  OutlinedButton(onPressed: () => _date(true), child: Text(_starts == null ? 'Starts now' : 'Starts ${formatDate(isoDate(_starts!))}')),
                  OutlinedButton(onPressed: () => _date(false), child: Text(_ends == null ? 'No end date' : 'Ends ${formatDate(isoDate(_ends!))}')),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  OutlinedButton.icon(
                    onPressed: () => _pick(video: false),
                    icon: const Icon(Icons.image_outlined),
                    label: Text(_media == null && !_editing ? 'Choose image' : 'Use a new image'),
                  ),
                  if (_placement == 'fullscreen')
                    OutlinedButton.icon(onPressed: () => _pick(video: true), icon: const Icon(Icons.videocam_outlined), label: const Text('Choose video')),
                ],
              ),
              if (_media != null && !_isVideo)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: AspectRatio(
                    aspectRatio: _placement == 'fullscreen' ? 9 / 12 : 16 / 9,
                    child: Image.memory(_media!, fit: BoxFit.contain),
                  ),
                ),
              if (_media != null && _isVideo)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Row(
                    children: <Widget>[
                      const Icon(Icons.movie_outlined, color: kMuted),
                      const SizedBox(width: 8),
                      Text('Video ready$size'),
                    ],
                  ),
                ),
              if (_media == null && _editing)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text('Keeping the current ${_e['media_type'] == 'video' ? 'video' : 'image'}.', style: const TextStyle(color: kMuted)),
                ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
        FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? 'Uploading...' : (_editing ? 'Save' : 'Create'))),
      ],
    );
  }
}

String? imageMime(Uint8List b) {
  if (b.length > 8 && b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) return 'image/png';
  if (b.length > 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) return 'image/jpeg';
  if (b.length > 12 && String.fromCharCodes(b.sublist(0, 4)) == 'RIFF' && String.fromCharCodes(b.sublist(8, 12)) == 'WEBP') return 'image/webp';
  return null;
}

// ------------------------------------------------------------------ Contact inbox

class InboxPage extends StatefulWidget {
  const InboxPage({super.key});

  @override
  State<InboxPage> createState() => _InboxPageState();
}

class _InboxPageState extends State<InboxPage> {
  int _reload = 0;
  bool _openOnly = true;

  Future<void> _status(Json m, String status) async {
    final bool ok = await runAction(context, () => ApiClient.instance.patch('/api/contact/${m['id']}/status', <String, dynamic>{'status': status}));
    if (ok) setState(() => _reload++);
  }

  void _open(Json m) {
    if (m['status'] == 'new') _status(m, 'read');
    showDialog<void>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(text(m['subject'])),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                SelectableText(
                  '${text(m['name'])} · ${text(m['email'])}${'${m['phone'] ?? ''}'.isEmpty ? '' : ' · ${m['phone']}'}',
                  style: const TextStyle(color: kMuted),
                ),
                Text(formatDateTime(m['created_at']), style: const TextStyle(color: kMuted, fontSize: 12)),
                const SizedBox(height: 12),
                SelectableText(text(m['message'])),
              ],
            ),
          ),
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close')),
          if (m['status'] != 'resolved')
            FilledButton(
              onPressed: () {
                Navigator.of(context).pop();
                _status(m, 'resolved');
              },
              child: const Text('Mark resolved'),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Loader<List<Json>>(
      reloadKey: _reload,
      load: () => ApiClient.instance.items('/api/contact'),
      builder: (BuildContext context, List<Json> all, Future<void> Function() reload) {
        final List<Json> items = _openOnly ? all.where((Json m) => m['status'] != 'resolved').toList() : all;
        return PageBody(
          children: <Widget>[
            const PageTitle('Contact inbox', subtitle: 'Messages sent from the contact form.'),
            Panel(
              title: '${items.length} message${items.length == 1 ? '' : 's'}',
              actions: <Widget>[FilterChip(label: const Text('Open only'), selected: _openOnly, onSelected: (bool v) => setState(() => _openOnly = v))],
              child: items.isEmpty
                  ? const EmptyState('Inbox is clear.', icon: Icons.mark_email_read_outlined)
                  : Column(
                      children: items
                          .map(
                            (Json m) => ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(
                                m['status'] == 'new' ? Icons.mark_email_unread_outlined : Icons.mail_outline,
                                color: m['status'] == 'new' ? kBrand : kMuted,
                              ),
                              title: Text(text(m['subject']), style: TextStyle(fontWeight: m['status'] == 'new' ? FontWeight.w700 : FontWeight.w500)),
                              subtitle: Text(
                                '${text(m['name'])} · ${formatDateTime(m['created_at'])}\n${text(m['message'])}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              isThreeLine: true,
                              trailing: Pill(statusTone(m['status'])),
                              onTap: () => _open(m),
                            ),
                          )
                          .toList(),
                    ),
            ),
          ],
        );
      },
    );
  }
}

// ------------------------------------------------------------------ Reviews moderation

class ReviewsAdminPage extends StatefulWidget {
  const ReviewsAdminPage({super.key});

  @override
  State<ReviewsAdminPage> createState() => _ReviewsAdminPageState();
}

class _ReviewsAdminPageState extends State<ReviewsAdminPage> {
  int _reload = 0;

  Future<void> _set(Json r, String status) async {
    final bool ok = await runAction(
      context,
      () => ApiClient.instance.patch('/api/testimonials/${r['id']}/status', <String, dynamic>{'status': status}),
      success: status == 'approved' ? 'Review published.' : 'Review hidden.',
    );
    if (ok) setState(() => _reload++);
  }

  @override
  Widget build(BuildContext context) {
    return Loader<List<Json>>(
      reloadKey: _reload,
      load: () => ApiClient.instance.items('/api/testimonials', query: <String, String>{'admin': 'true'}),
      builder: (BuildContext context, List<Json> items, Future<void> Function() reload) => PageBody(
        children: <Widget>[
          const PageTitle('Reviews', subtitle: 'Approve reviews before they appear on the public site.'),
          Panel(
            child: items.isEmpty
                ? const EmptyState('No reviews yet.', icon: Icons.star_outline)
                : Column(
                    children: items.map((Json r) {
                      final int rating = (int.tryParse('${r['rating']}') ?? 0).clamp(0, 5);
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Row(
                          children: <Widget>[
                            Flexible(
                              child: Text(text(r['name']), style: const TextStyle(fontWeight: FontWeight.w700)),
                            ),
                            const SizedBox(width: 8),
                            ...List<Widget>.generate(5, (int i) => Icon(i < rating ? Icons.star : Icons.star_border, size: 14, color: const Color(0xFFF59E0B))),
                          ],
                        ),
                        subtitle: Text('${text(r['message'])}\n${formatDate(r['created_at'])}'),
                        isThreeLine: true,
                        trailing: Wrap(
                          spacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: <Widget>[
                            Pill(statusTone(r['status'])),
                            if (r['status'] != 'approved')
                              IconButton(
                                tooltip: 'Publish',
                                icon: const Icon(Icons.check_circle_outline, color: Color(0xFF067647)),
                                onPressed: () => _set(r, 'approved'),
                              ),
                            if (r['status'] != 'rejected')
                              IconButton(tooltip: 'Hide', icon: const Icon(Icons.visibility_off_outlined), onPressed: () => _set(r, 'rejected')),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ Audit Logs

class ActivityLogsPage extends StatefulWidget {
  const ActivityLogsPage({super.key});

  @override
  State<ActivityLogsPage> createState() => _ActivityLogsPageState();
}

class _ActivityLogsPageState extends State<ActivityLogsPage> {
  int _page = 1;
  int _total = 0;
  static const int _limit = 25;
  List<Json> _items = <Json>[];
  bool _busy = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final Json res = await ApiClient.instance.getMap('/api/activity-logs', query: <String, String>{'page': '$_page', 'limit': '$_limit'});
      setState(() {
        _items = asMaps(res['items']);
        _total = int.tryParse('${res['total']}') ?? 0;
      });
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final int pages = (_total / _limit).ceil().clamp(1, 100000);
    return PageBody(
      children: <Widget>[
        PageTitle('Activity Logs', subtitle: 'Audit trail of administrative and staff actions with IP address.'),
        Panel(
          title: '$_total recorded activities',
          actions: <Widget>[IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh), onPressed: _load)],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (_error != null) Notice(_error!),
              if (_busy && _items.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_items.isEmpty)
                const EmptyState('No activity logged yet.', icon: Icons.history)
              else
                RecordTable(
                  columns: const <String>['Time', 'User', 'Role', 'Action', 'Description', 'IP Address'],
                  rows: _items
                      .map(
                        (Json l) => <Widget>[
                          Text(formatDate(l['created_at']), style: const TextStyle(fontSize: 12, color: kMuted)),
                          Text(text(l['user_name'] ?? l['user_email'] ?? 'System'), style: const TextStyle(fontWeight: FontWeight.w600)),
                          Pill(statusTone(l['user_role'] ?? 'system')),
                          Text(text(l['action']), style: const TextStyle(fontWeight: FontWeight.w500)),
                          Text(text(l['description'])),
                          Text(text(l['ip_address'] ?? '-'), style: const TextStyle(fontSize: 12, color: kMuted)),
                        ],
                      )
                      .toList(),
                ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: <Widget>[
                  Text('Page $_page of $pages', style: const TextStyle(color: kMuted)),
                  IconButton(
                    tooltip: 'Previous page',
                    onPressed: _page > 1
                        ? () {
                            setState(() => _page--);
                            _load();
                          }
                        : null,
                    icon: const Icon(Icons.chevron_left),
                  ),
                  IconButton(
                    tooltip: 'Next page',
                    onPressed: _page < pages
                        ? () {
                            setState(() => _page++);
                            _load();
                          }
                        : null,
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
