import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/downloads.dart';
import '../core/format.dart';
import '../core/widgets.dart';

const SizedBox _gap = SizedBox(height: 12);

/// Settings > Documents: the JMR templates (RC Card and Licence Card).
/// Admins edit the wording, colour, logo, fields and signature; the "not a government document" notice is fixed.
class DocumentTemplatesPanel extends StatelessWidget {
  const DocumentTemplatesPanel({super.key});

  @override
  Widget build(BuildContext context) {
    return Loader<Json>(
      load: () => ApiClient.instance.getMap('/api/settings/document-templates'),
      builder: (BuildContext context, Json data, Future<void> Function() reload) => Panel(
        title: 'Document templates',
        subtitle: 'JMR documents customers and staff download for each vehicle. Edit a template, save it, then use Preview to see the PDF.',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            for (final Json t in asMaps(data['items'])) _TemplateEditor(key: ValueKey<String>('${t['key']}'), data: t, notice: '${data['notice'] ?? ''}'),
          ],
        ),
      ),
    );
  }
}

class _TemplateEditor extends StatefulWidget {
  const _TemplateEditor({super.key, required this.data, required this.notice});
  final Json data;
  final String notice;

  @override
  State<_TemplateEditor> createState() => _TemplateEditorState();
}

class _TemplateEditorState extends State<_TemplateEditor> {
  static const List<(String, String)> _palette = <(String, String)>[
    ('#D92D20', 'JMR red'),
    ('#1D4ED8', 'Blue'),
    ('#047857', 'Green'),
    ('#1E3A8A', 'Navy'),
    ('#7C3AED', 'Purple'),
    ('#111827', 'Black'),
  ];

  late Json _d = widget.data;
  late final String _key = '${_d['key']}';
  late bool _enabled = _d['enabled'] != false;
  late bool _qr = _d['show_qr'] != false;
  late bool _validity = _d['show_validity'] != false;
  late final Set<String> _fields = <String>{...(_d['fields'] as List<dynamic>? ?? <dynamic>[]).map((dynamic f) => '$f')};
  late final Map<String, TextEditingController> _c = <String, TextEditingController>{
    for (final String k in <String>['name', 'title', 'subtitle', 'color', 'footer', 'statement', 'signatory_name', 'signatory_title'])
      k: TextEditingController(text: '${_d[k] ?? ''}'),
  };
  String? _logoData;
  String? _signatureData;
  bool _removeLogo = false;
  bool _removeSignature = false;
  bool _busy = false;

  bool get _certificate => _key == 'certificate';

  @override
  void dispose() {
    for (final TextEditingController c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<String?> _pickImage() async {
    final PlatformFile? file = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: <String>['png', 'jpg', 'jpeg']);
    if (file == null) return null;
    final Uint8List bytes = await file.readAsBytes();
    final bool png = bytes.length > 8 && bytes[0] == 0x89 && bytes[1] == 0x50;
    final bool jpg = bytes.length > 3 && bytes[0] == 0xFF && bytes[1] == 0xD8;
    if (!png && !jpg) {
      if (mounted) showMessage(context, 'Choose a PNG or JPEG image.');
      return null;
    }
    if (bytes.length > 2 * 1024 * 1024) {
      if (mounted) showMessage(context, 'The image must be smaller than 2 MB.');
      return null;
    }
    return base64Encode(bytes);
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    await runAction(context, () async {
      final Json r = asMap(
        await ApiClient.instance.patch('/api/settings/document-templates/$_key', <String, dynamic>{
          'enabled': _enabled,
          'show_qr': _qr,
          'show_validity': _validity,
          'fields': _fields.toList(),
          for (final MapEntry<String, TextEditingController> e in _c.entries) e.key: e.value.text.trim(),
          'logo_data': ?_logoData,
          'signature_data': ?_signatureData,
          if (_removeLogo) 'remove_logo': true,
          if (_removeSignature) 'remove_signature': true,
        }),
      );
      if (!mounted) return;
      setState(() {
        _d = <String, dynamic>{..._d, ...asMap(r['item'])};
        _c['color']!.text = '${_d['color']}';
        _logoData = null;
        _signatureData = null;
        _removeLogo = false;
        _removeSignature = false;
      });
    }, success: '${_c['name']!.text.trim()} saved.');
    if (mounted) setState(() => _busy = false);
  }

  Color _parse(String hex) {
    final int? v = int.tryParse(hex.replaceFirst('#', ''), radix: 16);
    return v == null ? kBrand : Color(0xFF000000 | v);
  }

  Widget _imageRow({
    required String label,
    required bool saved,
    required String? pending,
    required bool removing,
    required VoidCallback onPick,
    required VoidCallback onRemove,
    required String hint,
  }) {
    final String state = pending != null
        ? 'New image chosen - save to apply'
        : removing
        ? 'Will be removed when you save'
        : (saved ? 'Uploaded' : hint);
    return Row(
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
              Text(state, style: const TextStyle(color: kMuted, fontSize: 12)),
            ],
          ),
        ),
        if (pending != null) Padding(padding: const EdgeInsets.only(right: 8), child: Image.memory(base64Decode(pending), height: 36)),
        OutlinedButton.icon(onPressed: onPick, icon: const Icon(Icons.upload_outlined), label: const Text('Upload')),
        if (saved || pending != null) TextButton(onPressed: onRemove, child: const Text('Remove')),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<Json> options = asMaps(_d['field_options']);
    final Color color = _parse(_c['color']!.text);
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: Color(0xFFEAECF0)),
      ),
      child: ExpansionTile(
        shape: const Border(),
        leading: Icon(_certificate ? Icons.workspace_premium_outlined : (_key == 'rc' ? Icons.credit_card : Icons.badge_outlined), color: color),
        title: Text(_c['name']!.text, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(_certificate ? 'A4 certificate' : 'Card size (85.6 x 54 mm), front and back'),
        trailing: Pill(_enabled ? Tone.good('Customers can download') : Tone.neutral('Off for customers')),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        expandedAlignment: Alignment.centerLeft,
        children: <Widget>[
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Customers can download this document'),
            subtitle: const Text('Admins and staff can always download it.'),
            value: _enabled,
            onChanged: (bool v) => setState(() => _enabled = v),
          ),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: <Widget>[
              SizedBox(
                width: 260,
                child: TextField(controller: _c['name'], decoration: inputStyle('Name shown in the app'), onChanged: (_) => setState(() {})),
              ),
              SizedBox(
                width: 260,
                child: TextField(controller: _c['title'], decoration: inputStyle('Title printed on the document')),
              ),
              SizedBox(
                width: 340,
                child: TextField(controller: _c['subtitle'], decoration: inputStyle('Subtitle (optional)')),
              ),
            ],
          ),
          _gap,
          const Text('Colour', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              for (final (String, String) p in _palette)
                Tooltip(
                  message: p.$2,
                  child: InkWell(
                    onTap: () => setState(() => _c['color']!.text = p.$1),
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: _parse(p.$1),
                        shape: BoxShape.circle,
                        border: Border.all(color: _c['color']!.text.toUpperCase() == p.$1 ? Colors.black : Colors.transparent, width: 2),
                      ),
                    ),
                  ),
                ),
              SizedBox(
                width: 130,
                child: TextField(controller: _c['color'], decoration: inputStyle('Hex'), onChanged: (_) => setState(() {})),
              ),
            ],
          ),
          _gap,
          _imageRow(
            label: 'Logo',
            saved: _d['has_logo'] == true && !_removeLogo,
            pending: _logoData,
            removing: _removeLogo,
            hint: 'Uses the logo from Shared branding below',
            onPick: () async {
              final String? data = await _pickImage();
              if (data != null) {
                setState(() {
                  _logoData = data;
                  _removeLogo = false;
                });
              }
            },
            onRemove: () => setState(() {
              _logoData = null;
              _removeLogo = true;
            }),
          ),
          if (_certificate) ...<Widget>[
            _gap,
            TextField(
              controller: _c['statement'],
              maxLines: 4,
              decoration: inputStyle('Certificate statement', helper: 'Placeholders: {{business_name}}, {{vehicle_number}}, {{owner_name}}, {{date}}'),
            ),
            _gap,
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: <Widget>[
                SizedBox(
                  width: 260,
                  child: TextField(controller: _c['signatory_name'], decoration: inputStyle('Signatory name')),
                ),
                SizedBox(
                  width: 260,
                  child: TextField(controller: _c['signatory_title'], decoration: inputStyle('Signatory title')),
                ),
              ],
            ),
            _gap,
            _imageRow(
              label: 'Signature',
              saved: _d['has_signature'] == true && !_removeSignature,
              pending: _signatureData,
              removing: _removeSignature,
              hint: 'No signature image',
              onPick: () async {
                final String? data = await _pickImage();
                if (data != null) {
                  setState(() {
                    _signatureData = data;
                    _removeSignature = false;
                  });
                }
              },
              onRemove: () => setState(() {
                _signatureData = null;
                _removeSignature = true;
              }),
            ),
          ],
          _gap,
          Row(
            children: <Widget>[
              const Expanded(
                child: Text('Fields to print', style: TextStyle(fontWeight: FontWeight.w600)),
              ),
              TextButton(onPressed: () => setState(() => _fields.addAll(options.map((Json o) => '${o['key']}'))), child: const Text('All')),
              TextButton(onPressed: () => setState(_fields.clear), child: const Text('None')),
            ],
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              for (final Json o in options)
                FilterChip(
                  label: Text('${o['label']}'),
                  selected: _fields.contains('${o['key']}'),
                  onSelected: (bool on) => setState(() => on ? _fields.add('${o['key']}') : _fields.remove('${o['key']}')),
                ),
            ],
          ),
          if (!_certificate)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text('Cards have room for about 8 fields on the front.', style: TextStyle(color: kMuted, fontSize: 12)),
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Show the validity table'),
            value: _validity,
            onChanged: (bool v) => setState(() => _validity = v),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Show the QR code'),
            subtitle: const Text('Opens the public vehicle status page for this vehicle.'),
            value: _qr,
            onChanged: (bool v) => setState(() => _qr = v),
          ),
          TextField(controller: _c['footer'], decoration: inputStyle('Footer line (optional)')),
          _gap,
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: const Color(0xFFFFF7E6), borderRadius: BorderRadius.circular(8)),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Icon(Icons.lock_outline, size: 16, color: Color(0xFF8A5A00)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('Always printed, not editable: ${widget.notice}', style: const TextStyle(color: Color(0xFF8A5A00), fontSize: 12)),
                ),
              ],
            ),
          ),
          _gap,
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            children: <Widget>[
              OutlinedButton.icon(
                onPressed: () => openExternal(context, ApiClient.instance.uri('/api/settings/document-templates/$_key/preview.pdf')),
                icon: const Icon(Icons.visibility_outlined),
                label: const Text('Preview PDF (saved version)'),
              ),
              FilledButton.icon(onPressed: _busy ? null : _save, icon: const Icon(Icons.save_outlined), label: const Text('Save template')),
            ],
          ),
        ],
      ),
    );
  }
}
