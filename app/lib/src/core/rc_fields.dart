import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'format.dart';
import 'widgets.dart';

enum RcKind { text, number, money, date, tax, address }

/// One registration-certificate field from PeriOne Vahan (`rc…` in the response) and its JMR column.
class RcField {
  const RcField(this.key, this.label, this.source, {this.kind = RcKind.text});
  final String key;
  final String label;
  final String source;
  final RcKind kind;
}

/// The 27 RC fields JMR keeps for every vehicle, grouped as they are shown and edited.
const List<(String, List<RcField>)> kRcGroups = <(String, List<RcField>)>[
  (
    'Registration',
    <RcField>[
      RcField('vehicle_number', 'Registration number', 'rcRegnNo'),
      RcField('registration_date', 'Registration date', 'rcRegnDt', kind: RcKind.date),
      RcField('registering_authority', 'Registered at', 'rcRegisteredAt'),
      RcField('vehicle_status', 'RC status', 'rcStatus'),
      RcField('vehicle_class', 'Vehicle class', 'rcVhClassDesc'),
      RcField('vehicle_type', 'Vehicle type', 'rcVhType'),
    ],
  ),
  (
    'Vehicle',
    <RcField>[
      RcField('maker_desc', 'Maker', 'rcMakerDesc'),
      RcField('maker_model', 'Model', 'rcMakerModel'),
      RcField('body_type_desc', 'Body type', 'rcBodyTypeDesc'),
      RcField('fuel_type', 'Fuel', 'rcFuelDesc'),
      RcField('color', 'Colour', 'rcColor'),
      RcField('manufacturer_month_year', 'Manufactured (month/year)', 'rcManuMonthYr'),
      RcField('seat_capacity', 'Seating capacity', 'rcSeatCap', kind: RcKind.number),
      RcField('unladen_weight', 'Unladen weight (kg)', 'rcUnldWt', kind: RcKind.number),
      RcField('cylinder_count', 'Cylinders', 'rcNoCyl', kind: RcKind.number),
      RcField('wheelbase', 'Wheelbase', 'rcWheelbase', kind: RcKind.number),
    ],
  ),
  (
    'Purchase and finance',
    <RcField>[
      RcField('purchase_date', 'Purchase date', 'rcPurchaseDt', kind: RcKind.date),
      RcField('sale_amount', 'Sale amount', 'rcSaleAmt', kind: RcKind.money),
      RcField('financer', 'Financer', 'rcFinancer'),
    ],
  ),
  (
    'Insurance and validity',
    <RcField>[
      RcField('insurance_company', 'Insurance company', 'rcInsuranceComp'),
      RcField('insurance_policy_no', 'Insurance policy number', 'rcInsurancePolicyNo'),
      RcField('insurance_valid_until', 'Insurance valid until', 'rcInsuranceUpto', kind: RcKind.date),
      RcField('permit_valid_until', 'State permit valid until', 'rcPermitValidUpto', kind: RcKind.date),
      RcField('national_permit_valid_until', 'National permit valid until', 'rcNpUpto', kind: RcKind.date),
      RcField('fitness_valid_until', 'Fitness valid until', 'rcFitUpto', kind: RcKind.date),
      RcField('pucc_valid_until', 'PUC valid until', 'rcPuccUpto', kind: RcKind.date),
      RcField('tax_valid_until', 'Road tax valid until', 'rcTaxUpto', kind: RcKind.tax),
    ],
  ),
  (
    'Address',
    <RcField>[
      RcField('present_address', 'Present address', 'rcPresentAddress', kind: RcKind.address),
      RcField('permanent_address', 'Permanent address', 'rcPermanentAddress', kind: RcKind.address),
    ],
  ),
];

/// All 27 RC fields in display order.
final List<RcField> kRcFields = <RcField>[for (final (String, List<RcField>) g in kRcGroups) ...g.$2];

/// Licence dates kept on the vehicle record (copied from the customer's own licence). Each still gets expiry alerts.
/// Permits are in "Insurance and validity" above: PeriOne returns them with the RC.
const List<(String, String)> kManualDates = <(String, String)>[
  ('lmv_mcmg_valid_until', 'LMV / MCWG licence valid until'),
  ('transport_valid_until', 'TRANS licence valid until'),
];

/// True when road tax is lifetime ("LTT" on the RC).
bool isLifetimeTax(Json v) => '${v['tax_valid_until_text'] ?? ''}'.trim().toUpperCase() == 'LTT' && parseDate(v['tax_valid_until']) == null;

/// How one RC field reads on screen.
String rcDisplay(Json v, RcField f) {
  final String raw = '${v[f.key] ?? ''}'.trim();
  switch (f.kind) {
    case RcKind.date:
      return formatDate(v[f.key]);
    case RcKind.tax:
      if (isLifetimeTax(v)) return 'Lifetime tax (LTT)';
      if (parseDate(v['tax_valid_until']) != null) return formatDate(v['tax_valid_until']);
      return text(v['tax_valid_until_text']);
    case RcKind.number:
      return raw.isEmpty ? '-' : raw.replaceAll(RegExp(r'\.0+$'), '');
    case RcKind.money:
      return raw.isEmpty ? '-' : formatMoney(raw);
    case RcKind.address:
      if (raw.isEmpty || RegExp(r'^\*+$').hasMatch(raw)) return 'Not shared by Vahan';
      return raw;
    case RcKind.text:
      if (f.key == 'vehicle_type') return <String, String>{'T': 'Transport (T)', 'N': 'Non-transport (N)'}[raw.toUpperCase()] ?? text(raw);
      return text(raw);
  }
}

/// Tone for a date field, so validity reads at a glance in the details grid.
Tone? rcTone(Json v, RcField f) {
  if (f.kind == RcKind.tax) {
    return isLifetimeTax(v) ? Tone.good('Lifetime') : (parseDate(v['tax_valid_until']) == null ? null : validityOf(v['tax_valid_until']));
  }
  if (f.kind == RcKind.date && f.key.endsWith('_valid_until')) return parseDate(v[f.key]) == null ? null : validityOf(v[f.key]);
  return null;
}

/// The vehicle's RC details in labelled groups, with owner contact first and optional extra dates last.
class RcDetails extends StatelessWidget {
  const RcDetails({super.key, required this.vehicle, this.showOwner = true, this.showManualDates = true, this.extra = const <Widget>[]});
  final Json vehicle;
  final bool showOwner;
  final bool showManualDates;
  final List<Widget> extra;

  Widget _cell(String label, String value, {Tone? tone, required double width}) {
    return SizedBox(
      width: width,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 12, right: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(label.toUpperCase(), style: const TextStyle(fontSize: 11, color: kMuted, letterSpacing: 0.4)),
            const SizedBox(height: 2),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Flexible(
                  child: SelectableText(value, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                ),
                if (tone != null) ...<Widget>[const SizedBox(width: 6), Pill(tone)],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _heading(String title) => Padding(
    padding: const EdgeInsets.only(top: 4, bottom: 8),
    child: Text(
      title,
      style: const TextStyle(fontWeight: FontWeight.w800, color: kBrand),
    ),
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (BuildContext context, BoxConstraints c) => _build(c.maxWidth));

  Widget _build(double maxWidth) {
    final int columns = maxWidth >= 920 ? 4 : (maxWidth >= 600 ? 3 : 2);
    final double w = (maxWidth / columns).floorToDouble();
    final double wide = (w * 2).clamp(0, maxWidth).toDouble();
    final Json v = vehicle;
    final List<(String, String)> manual = kManualDates.where(((String, String) d) => parseDate(v[d.$1]) != null).toList();
    final String licence = '${v['driving_license'] ?? ''}'.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (showOwner) ...<Widget>[
          _heading('Owner'),
          Wrap(
            children: <Widget>[
              _cell('Owner name', text(v['owner_name']), width: w),
              _cell('Mobile', text(v['owner_phone']), width: w),
              _cell('Alternate mobile', text(v['alternate_phone']), width: w),
              ...extra,
            ],
          ),
        ],
        for (final (String, List<RcField>) g in kRcGroups) ...<Widget>[
          _heading(g.$1),
          Wrap(
            children: <Widget>[for (final RcField f in g.$2) _cell(f.label, rcDisplay(v, f), tone: rcTone(v, f), width: f.kind == RcKind.address ? wide : w)],
          ),
        ],
        if (showManualDates && (manual.isNotEmpty || licence.isNotEmpty)) ...<Widget>[
          _heading('Licence and other dates (added by JMR)'),
          Wrap(
            children: <Widget>[
              if (licence.isNotEmpty) _cell('Driving licence number', licence, width: w),
              for (final (String, String) d in manual) _cell(d.$2, formatDate(v[d.$1]), tone: validityOf(v[d.$1]), width: w),
            ],
          ),
        ],
      ],
    );
  }
}
