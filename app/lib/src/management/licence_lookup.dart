import '../core/api.dart';

/// Looks a driving licence up on Vahan (PeriOne). [dob] is the holder's date of birth as day-month-year.
/// Returns driving_license, lmv_mcmg_valid_until, transport_valid_until (when on the licence),
/// licence_status, licence_type, licence_classes and licence_issue_date.
/// Vahan masks the holder's name, date of birth, address and photo, so those never come back.
Future<Json> lookupLicence(String number, String dob) async {
  final String dl = number.trim().toUpperCase().replaceAll(RegExp(r'\s+'), '');
  final String date = dob.trim().replaceAll(RegExp(r'[/.]'), '-');
  if (dl.length < 6) throw ApiException('Enter the driving licence number first.', 400);
  if (!RegExp(r'^\d{1,2}-\d{1,2}-\d{4}$').hasMatch(date)) {
    throw ApiException("Enter the licence holder's date of birth as day-month-year, for example 26-02-1993.", 400);
  }
  final Json r = asMap(await ApiClient.instance.post('/api/integrations/perione/dl', <String, dynamic>{'dl_number': dl, 'dob': date}));
  final Json licence = asMap(r['licence']);
  if ('${licence['driving_license'] ?? ''}'.isEmpty) throw ApiException('Vahan returned no licence details for $dl.', 404);
  return licence;
}

/// One line describing the licence, shown under the licence fields after a lookup.
String licenceSummary(Json licence) {
  final List<String> parts = <String>[
    if ('${licence['licence_status'] ?? ''}'.isNotEmpty) '${licence['licence_status']}',
    if ('${licence['licence_type'] ?? ''}'.isNotEmpty) '${licence['licence_type']}',
    if ('${licence['licence_classes'] ?? ''}'.isNotEmpty) '${licence['licence_classes']}',
  ];
  final String trans = '${licence['transport_valid_until'] ?? ''}'.isEmpty ? ' No transport (TRANS) validity on this licence.' : '';
  return 'From Vahan: ${parts.join(' · ')}.$trans';
}
