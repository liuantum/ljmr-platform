import 'package:material_ui/material_ui.dart' hide Text;

import '../core/api.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/widgets.dart';

/// Document dates a customer can enter and renew, in timeline order (label, vehicle field, renewal document name).
const List<List<String>> kCustomerDocuments = <List<String>>[
  <String>['Insurance', 'insurance_valid_until', 'Insurance'],
  <String>['State permit', 'permit_valid_until', 'Permit'],
  <String>['National permit', 'national_permit_valid_until', 'National permit'],
  <String>['Fitness (FC)', 'fitness_valid_until', 'Fitness certificate'],
  <String>['Road tax', 'tax_valid_until', 'Road tax'],
  <String>['PUC', 'pucc_valid_until', 'PUC certificate'],
];
// The driving licence (LMV / MCWG, TRANS) is the customer's own record: Profile > My driving licence.

/// Vehicle documents listed only when a date is on file (none at the moment: permits always show, as "Not on file" when missing).
const Set<String> kOptionalDocFields = <String>{};

/// Whether to list a document for this vehicle: RC dates always, optional ones only when a date is on file.
bool showDocument(Json vehicle, String field) => !kOptionalDocFields.contains(field) || parseDate(vehicle[field]) != null;

/// Renewal statuses that mean a document is already paid for / being worked on, so it cannot be renewed again yet.
const Set<String> kOpenRenewalStatuses = <String>{'payment_pending', 'new', 'assigned', 'in_progress'};

/// The latest renewal status for [documentKey] on [vehicle] (e.g. 'in_progress', 'completed'), or null when none.
String? renewalStatusOf(Json vehicle, String documentKey) {
  final dynamic status = asMap(vehicle['active_renewals'])[documentKey];
  return status == null || '$status'.isEmpty ? null : '$status';
}

/// Whether [documentKey] on [vehicle] already has a paid or pending renewal in progress.
bool renewalIsOpen(Json vehicle, String documentKey) => kOpenRenewalStatuses.contains(renewalStatusOf(vehicle, documentKey));

/// Document keys on [vehicle] with an open renewal.
List<String> openRenewals(Json vehicle) =>
    asMap(vehicle['active_renewals']).entries.where((MapEntry<String, dynamic> e) => kOpenRenewalStatuses.contains('${e.value}')).map((MapEntry<String, dynamic> e) => e.key).toList();

/// Customer-facing label and colour for a renewal status.
Tone renewalTone(String? status) {
  switch (status) {
    case 'payment_pending':
      return Tone.warn('Payment verifying');
    case 'new':
    case 'assigned':
      return Tone.info('Processing');
    case 'in_progress':
      return Tone.info('In progress');
    case 'completed':
      return Tone.good('Renewed');
    case 'declined':
      return Tone.bad('Declined');
    default:
      return Tone.neutral(humanize(status ?? ''));
  }
}

/// One line explaining a renewal status to the customer.
String renewalMessage(String? status) {
  switch (status) {
    case 'payment_pending':
      return 'We received your payment proof and are verifying it.';
    case 'new':
    case 'assigned':
      return 'Payment received. Your renewal is queued with our team.';
    case 'in_progress':
      return 'Payment received. Our team is processing this renewal.';
    case 'completed':
      return 'This renewal is complete.';
    case 'declined':
      return 'This renewal was declined. You can request it again.';
    default:
      return '';
  }
}

Future<List<Json>> loadMyVehicles() => ApiClient.instance.items('/api/vehicles', query: <String, String>{'limit': '100'});

/// The document on [vehicle] that expires soonest: (label, renewal name, days left), or null when no dates are on file.
(String, String, int)? soonestDocument(Json vehicle) {
  (String, String, int)? best;
  for (final List<String> d in kCustomerDocuments) {
    // A document already paid for and being renewed is not "due" any more.
    if (renewalIsOpen(vehicle, d[2])) continue;
    final int? days = daysUntil(vehicle[d[1]]);
    if (days != null && (best == null || days < best.$3)) best = (d[0], d[2], days);
  }
  return best;
}

/// Overall status of a vehicle for its card: pending approval, expired, expiring soon, or valid.
Tone vehicleTone(Json vehicle) {
  final String approval = '${vehicle['approval_status'] ?? ''}';
  if ('${vehicle['registration_fee_status'] ?? ''}' == 'unpaid') return Tone.bad('Fee unpaid');
  if (approval == 'pending') return Tone.warn('Pending approval');
  if (approval == 'rejected') return Tone.bad('Not approved');
  final (String, String, int)? soonest = soonestDocument(vehicle);
  final bool processing = openRenewals(vehicle).isNotEmpty;
  if (processing && (soonest == null || soonest.$3 > 30)) return Tone.info('Renewal processing');
  if (soonest == null) return Tone.neutral('No dates');
  if (soonest.$3 < 0) return Tone.bad('Expired');
  if (soonest.$3 <= 30) return Tone.warn('Expiring (${soonest.$3} day${soonest.$3 == 1 ? '' : 's'})');
  return Tone.good('Valid');
}

/// "Valid / Expiring soon / Expired" for one document date.
Tone documentTone(int? days) {
  if (days == null) return Tone.neutral('Not on file');
  if (days < 0) return Tone.bad('Expired');
  if (days <= 30) return Tone.warn('Expiring soon');
  return Tone.good('Valid');
}

/// "Expires in 12 days", "Expires today", "Expired 3 days ago".
String expiryPhrase(int days) => days < 0 ? 'Expired ${daysLabel(days)}' : (days == 0 ? 'Expires today' : 'Expires in ${daysLabel(days)}');

String daysLabel(int? days) {
  if (days == null) return '';
  if (days == 0) return 'today';
  if (days < 0) return '${-days} day${days == -1 ? '' : 's'} ago';
  return '$days day${days == 1 ? '' : 's'}';
}

String vehicleSubtitle(Json v) => <String>['${v['maker_desc'] ?? ''}'.trim(), '${v['maker_model'] ?? ''}'.trim()].where((String s) => s.isNotEmpty).join(' ');

/// Rounded square with a car icon, used on vehicle cards.
class VehicleAvatar extends StatelessWidget {
  const VehicleAvatar({super.key, this.size = 48, this.color});
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final Color c = color ?? kBrand;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: c.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(12)),
      child: Icon(Icons.directions_car_filled, color: c, size: size * 0.55),
    );
  }
}

/// White rounded card used across the customer screens.
class SoftCard extends StatelessWidget {
  const SoftCard({super.key, required this.child, this.onTap, this.padding = const EdgeInsets.all(14), this.margin = const EdgeInsets.only(bottom: 12)});
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets padding;
  final EdgeInsets margin;

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      margin: margin,
      color: Colors.white,
      surfaceTintColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0xFFEAECF0)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key, this.action, this.onAction});
  final String title;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 8),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          ),
          if (action != null) TextButton(onPressed: onAction, child: Text(action!)),
        ],
      ),
    );
  }
}

/// Red app bar used by customer screens.
PreferredSizeWidget redAppBar(String title, {List<Widget> actions = const <Widget>[], PreferredSizeWidget? bottom}) => AppBar(
  title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
  backgroundColor: kBrand,
  foregroundColor: Colors.white,
  surfaceTintColor: kBrand,
  actions: actions,
  bottom: bottom,
);

/// A date picker laid out like a text field. Shows "Not set" when empty.
class DateField extends StatelessWidget {
  const DateField({super.key, required this.label, required this.value, required this.onChanged, this.firstDate, this.lastDate, this.initialDate, this.clearable = true});
  final String label;
  final DateTime? value;
  final ValueChanged<DateTime?> onChanged;
  final DateTime? firstDate;
  final DateTime? lastDate;
  /// Where the calendar opens when no date is set (e.g. 30 years ago for a date of birth).
  final DateTime? initialDate;
  final bool clearable;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () async {
        final DateTime now = DateTime.now();
        final DateTime first = firstDate ?? DateTime(now.year - 20), last = lastDate ?? DateTime(now.year + 30);
        DateTime start = value ?? initialDate ?? now;
        if (start.isBefore(first)) start = first;
        if (start.isAfter(last)) start = last;
        final DateTime? picked = await showDatePicker(
          context: context,
          initialDate: start,
          firstDate: first,
          lastDate: last,
          initialDatePickerMode: initialDate != null && value == null ? DatePickerMode.year : DatePickerMode.day,
          helpText: label,
        );
        if (picked != null) onChanged(picked);
      },
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          isDense: true,
          prefixIcon: const Icon(Icons.event_outlined, size: 20),
          suffixIcon: value == null || !clearable ? null : IconButton(tooltip: 'Clear $label', icon: const Icon(Icons.close, size: 18), onPressed: () => onChanged(null)),
        ),
        child: Text(value == null ? 'Not set' : formatDate(isoDate(value!)), style: TextStyle(color: value == null ? kMuted : null)),
      ),
    );
  }
}

/// "5 min ago", "3 h ago", "2 d ago", or a date.
String timeAgo(dynamic value) {
  final DateTime? at = parseDate(value);
  if (at == null) return '';
  final Duration d = DateTime.now().difference(at);
  if (d.inMinutes < 1) return 'now';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  if (d.inHours < 24) return '${d.inHours} h ago';
  if (d.inDays < 7) return '${d.inDays} d ago';
  return formatDate(value);
}

/// Date-of-birth picker: opens on a year list, 16 to 100 years ago.
class DobField extends StatelessWidget {
  const DobField({super.key, required this.value, required this.onChanged, this.label = 'Date of birth'});
  final DateTime? value;
  final ValueChanged<DateTime?> onChanged;
  final String label;

  @override
  Widget build(BuildContext context) {
    final DateTime now = DateTime.now();
    return DateField(
      label: label,
      value: value,
      onChanged: onChanged,
      firstDate: DateTime(now.year - 100),
      lastDate: DateTime(now.year - 16, now.month, now.day),
      initialDate: DateTime(now.year - 30),
      clearable: false,
    );
  }
}
