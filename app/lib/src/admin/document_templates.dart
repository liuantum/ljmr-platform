import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/downloads.dart';
import '../core/format.dart';
import '../core/widgets.dart';

/// Settings > Documents: Official Indian Union RC & DL Card HTML Templates.
/// Allows administrators to preview the exact HTML smart-card format and manage download availability.
class DocumentTemplatesPanel extends StatelessWidget {
  const DocumentTemplatesPanel({super.key});

  @override
  Widget build(BuildContext context) {
    return Panel(
      title: 'Official Document Templates',
      subtitle: 'Government-standard RC Card & Driving Licence HTML templates with Ashoka emblem cutout, dynamic QR codes, and smart card layouts.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: const <Widget>[
          _OfficialRcCardTile(),
          SizedBox(height: 12),
          _OfficialDlCardTile(),
        ],
      ),
    );
  }
}

class _OfficialRcCardTile extends StatelessWidget {
  const _OfficialRcCardTile();

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: Color(0xFFEAECF0)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF8FF),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.credit_card, color: Color(0xFF1E3A8A), size: 24),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: const <Widget>[
                      Text('Indian Union Vehicle Registration Certificate (RC)', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                      SizedBox(height: 2),
                      Text('Official smart card layout (85.6 x 54 mm ratio), Ashoka emblem curve cutout, transport badges, and back-side QR specifications.', style: TextStyle(color: kMuted, fontSize: 13)),
                    ],
                  ),
                ),
                Pill(Tone.good('Active')),
              ],
            ),
            const SizedBox(height: 16),
            const Divider(height: 1, color: Color(0xFFEAECF0)),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                Row(
                  children: const <Widget>[
                    Icon(Icons.check_circle_outline, color: Color(0xFF047857), size: 18),
                    SizedBox(width: 6),
                    Text('Auto-populated from PeriOne / Vahan record', style: TextStyle(color: Color(0xFF344054), fontSize: 13, fontWeight: FontWeight.w500)),
                  ],
                ),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF1E3A8A),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () => openExternal(context, ApiClient.instance.uri('/api/settings/document-templates/rc/preview.html')),
                  icon: const Icon(Icons.visibility_outlined, size: 18),
                  label: const Text('Preview Official RC Template'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _OfficialDlCardTile extends StatelessWidget {
  const _OfficialDlCardTile();

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: Color(0xFFEAECF0)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF0FDF4),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.badge_outlined, color: Color(0xFF0F766E), size: 24),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: const <Widget>[
                      Text('Indian Union Driving Licence (DL)', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                      SizedBox(height: 2),
                      Text('Official smart card layout, driver photo/signature block, NT/TR validity, back QR code, and vehicle endorsement categories table.', style: TextStyle(color: kMuted, fontSize: 13)),
                    ],
                  ),
                ),
                Pill(Tone.good('Active')),
              ],
            ),
            const SizedBox(height: 16),
            const Divider(height: 1, color: Color(0xFFEAECF0)),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                Row(
                  children: const <Widget>[
                    Icon(Icons.check_circle_outline, color: Color(0xFF047857), size: 18),
                    SizedBox(width: 6),
                    Text('Auto-populated from Sarathi / DL record', style: TextStyle(color: Color(0xFF344054), fontSize: 13, fontWeight: FontWeight.w500)),
                  ],
                ),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF0F766E),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () => openExternal(context, ApiClient.instance.uri('/api/settings/document-templates/dl/preview.html')),
                  icon: const Icon(Icons.visibility_outlined, size: 18),
                  label: const Text('Preview Official DL Template'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
