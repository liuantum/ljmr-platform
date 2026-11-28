import 'package:material_ui/material_ui.dart';

const List<String> _months = <String>['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// Parses API dates. Plain 'YYYY-MM-DD' values are calendar dates and are kept as such (no time-zone shift).
DateTime? parseDate(dynamic value) {
  if (value == null) return null;
  final String raw = '$value'.trim();
  if (raw.isEmpty) return null;
  final RegExpMatch? plain = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(raw);
  if (plain != null) return DateTime(int.parse(plain.group(1)!), int.parse(plain.group(2)!), int.parse(plain.group(3)!));
  return DateTime.tryParse(raw)?.toLocal();
}

String formatDate(dynamic value) {
  final DateTime? date = parseDate(value);
  if (date == null) return '-';
  return '${date.day.toString().padLeft(2, '0')} ${_months[date.month - 1]} ${date.year}';
}

String formatDateTime(dynamic value) {
  final DateTime? date = parseDate(value);
  if (date == null) return '-';
  final String hh = date.hour.toString().padLeft(2, '0'), mm = date.minute.toString().padLeft(2, '0');
  return '${formatDate(value)}, $hh:$mm';
}

/// 'YYYY-MM-DD' for sending dates to the API.
String isoDate(DateTime date) => '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

String formatMoney(dynamic value) {
  final double? amount = double.tryParse('${value ?? ''}');
  if (amount == null) return '-';
  final bool whole = amount == amount.roundToDouble();
  final String fixed = whole ? amount.abs().toStringAsFixed(0) : amount.abs().toStringAsFixed(2);
  final List<String> parts = fixed.split('.');
  // Indian grouping: 18,81,746.
  String digits = parts.first, grouped = '';
  if (digits.length > 3) {
    grouped = ',${digits.substring(digits.length - 3)}';
    digits = digits.substring(0, digits.length - 3);
    while (digits.length > 2) {
      grouped = ',${digits.substring(digits.length - 2)}$grouped';
      digits = digits.substring(0, digits.length - 2);
    }
    grouped = '$digits$grouped';
  } else {
    grouped = digits;
  }
  return '${amount < 0 ? '-' : ''}₹$grouped${parts.length > 1 ? '.${parts[1]}' : ''}';
}

String text(dynamic value) {
  final String out = '${value ?? ''}'.trim();
  return out.isEmpty ? '-' : out;
}

String humanize(String value) {
  final String spaced = value.replaceAll('_', ' ').trim();
  if (spaced.isEmpty) return '-';
  return spaced[0].toUpperCase() + spaced.substring(1);
}

class Tone {
  const Tone(this.label, this.color, this.background);
  final String label;
  final Color color;
  final Color background;

  static const Color _green = Color(0xFF067647), _greenBg = Color(0xFFD1FADF);
  static const Color _amber = Color(0xFFB54708), _amberBg = Color(0xFFFEF0C7);
  static const Color _red = Color(0xFFB42318), _redBg = Color(0xFFFEE4E2);
  static const Color _grey = Color(0xFF475467), _greyBg = Color(0xFFF2F4F7);

  static Tone good(String label) => Tone(label, _green, _greenBg);
  static Tone warn(String label) => Tone(label, _amber, _amberBg);
  static Tone bad(String label) => Tone(label, _red, _redBg);
  static Tone neutral(String label) => Tone(label, _grey, _greyBg);
  static Tone info(String label) => Tone(label, const Color(0xFF175CD3), const Color(0xFFD1E9FF));
}

Tone validityOf(dynamic value) {
  final DateTime? date = parseDate(value);
  if (date == null) return Tone.neutral('Not on file');
  final DateTime now = DateTime.now();
  final int days = DateTime(date.year, date.month, date.day).difference(DateTime(now.year, now.month, now.day)).inDays;
  if (days < 0) return Tone.bad('Expired');
  if (days == 0) return Tone.warn('Expires today');
  if (days <= 30) return Tone.warn('Due in $days day${days == 1 ? '' : 's'}');
  return Tone.good('Valid');
}

Tone statusTone(dynamic raw) {
  final String status = '${raw ?? ''}'.toLowerCase();
  final String label = humanize(status);
  switch (status) {
    case 'approved':
    case 'success':
    case 'active':
    case 'completed':
    case 'paid':
    case 'resolved':
    case 'sent':
    case 'delivered':
      return Tone.good(label);
    case 'pending':
    case 'new':
    case 'assigned':
    case 'in_progress':
    case 'open':
    case 'queued':
    case 'scheduled':
    case 'read':
    case 'draft':
      return Tone.warn(label);
    case 'rejected':
    case 'failed':
    case 'declined':
    case 'blocked':
    case 'disputed':
    case 'expired':
      return Tone.bad(label);
    default:
      return Tone.neutral(label);
  }
}

/// Document dates kept for every vehicle, in display order.
/// Each row: label, vehicle field, and the document name used for renewal requests.
const List<List<String>> kValidityFields = <List<String>>[
  <String>['Insurance', 'insurance_valid_until', 'Insurance'],
  <String>['State permit', 'permit_valid_until', 'Permit'],
  <String>['National permit', 'national_permit_valid_until', 'National permit'],
  <String>['Fitness', 'fitness_valid_until', 'Fitness certificate'],
  <String>['Pollution (PUC)', 'pucc_valid_until', 'PUC certificate'],
  <String>['Road tax', 'tax_valid_until', 'Road tax'],
  <String>['LMV / MCWG licence', 'lmv_mcmg_valid_until', 'LMV / MC / MG'],
  <String>['Transport licence', 'transport_valid_until', 'Transport certificate'],
];

/// Whole days from today until [value] (negative when it has passed), or null when there is no date.
int? daysUntil(dynamic value) {
  final DateTime? date = parseDate(value);
  if (date == null) return null;
  final DateTime now = DateTime.now();
  return DateTime(date.year, date.month, date.day).difference(DateTime(now.year, now.month, now.day)).inDays;
}
