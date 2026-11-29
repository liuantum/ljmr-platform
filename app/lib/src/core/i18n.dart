import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart' as m;

/// The customer app's language: English ('en') or Telugu ('te'). Chosen in Profile → Language,
/// remembered on the device, and used only inside the customer app (staff and admin stay in English).
class AppLanguage {
  AppLanguage._();

  static final m.ValueNotifier<String> code = m.ValueNotifier<String>('en');
  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static const String _key = 'app_language';

  static bool get isTelugu => code.value == 'te';

  /// Called when the customer app opens.
  static Future<void> load() async {
    try {
      code.value = (await _storage.read(key: _key)) == 'te' ? 'te' : 'en';
    } catch (_) {
      // Keep English if the device storage cannot be read.
    }
  }

  static Future<void> set(String value) async {
    code.value = value == 'te' ? 'te' : 'en';
    try {
      await _storage.write(key: _key, value: code.value);
    } catch (_) {
      // The choice still applies for this session.
    }
  }

  /// Called when the customer app closes (sign-out), so sign-in screens and other portals show English.
  static void reset() => code.value = 'en';
}

/// Translates one piece of customer-app text. Unknown text is shown as it is (English).
String tr(String s) {
  if (!AppLanguage.isTelugu || s.trim().isEmpty) return s;
  final String? exact = _te[s] ?? _te[s.trim()] ?? _teServer[s] ?? _teServer[s.trim()];
  if (exact != null) return exact;
  if (s.contains(' · ')) return s.split(' · ').map(tr).join(' · ');
  for (final (RegExp, String Function(Match)) p in _patterns) {
    final Match? match = p.$1.firstMatch(s);
    if (match != null) return p.$2(match);
  }
  return s;
}

/// Drop-in replacement for Text in the customer app: shows the text in the chosen language and
/// updates as soon as the language changes.
class Text extends m.StatelessWidget {
  const Text(this.data, {super.key, this.style, this.maxLines, this.overflow, this.textAlign});
  final String data;
  final m.TextStyle? style;
  final int? maxLines;
  final m.TextOverflow? overflow;
  final m.TextAlign? textAlign;

  @override
  m.Widget build(m.BuildContext context) {
    return m.ValueListenableBuilder<String>(
      valueListenable: AppLanguage.code,
      builder: (m.BuildContext context, String _, m.Widget? _) =>
          m.Text(tr(data), style: style, maxLines: maxLines, overflow: overflow, textAlign: textAlign),
    );
  }
}

String _days(String n) => n == '1' ? '1 రోజు' : '$n రోజులు';
String _inDays(String n) => n == '1' ? '1 రోజులో' : '$n రోజుల్లో';
String _daysAgo(String n) => n == '1' ? '1 రోజు క్రితం' : '$n రోజుల క్రితం';

final List<(RegExp, String Function(Match))> _patterns = <(RegExp, String Function(Match))>[
  // Lines with numbers, names and dates (most specific first).
  (RegExp(r'^Pay (₹\S+) for (.+)$'), (Match x) => '${x[2]} కోసం ${x[1]} చెల్లించండి'),
  (RegExp(r'^(\d+) fines? found for (.+)\.$'), (Match x) => '${x[2]} కు ${x[1]} జరిమానాలు ఉన్నాయి.'),
  (RegExp(r'^(.+?)  \((.+)\)$'), (Match x) => '${x[1]}  (${tr(x[2]!)})'),
  (RegExp(r'^(\d+) days?$'), (Match x) => _days(x[1]!)),
  (RegExp(r'^today$'), (Match x) => 'ఈ రోజు'),
  (RegExp(r'^expired today$'), (Match x) => 'ఈ రోజు గడువు ముగిసింది'),
  (RegExp(r'^expired (\d+) days? ago$'), (Match x) => '${_daysAgo(x[1]!)} గడువు ముగిసింది'),
  (RegExp(r'^(.+) You can still enter the details yourself\.$'), (Match x) => '${tr(x[1]!)} అయినా మీరే వివరాలు నమోదు చేయవచ్చు.'),
  (
    RegExp(r'^A one-time registration fee of (₹\S+) is due when you add a vehicle\. Our team approves the vehicle after the payment is confirmed\.$'),
    (Match x) => 'వాహనాన్ని జోడించినప్పుడు ${x[1]} ఒకసారి రిజిస్ట్రేషన్ ఫీజు చెల్లించాలి. చెల్లింపు నిర్ధారణ తర్వాత మా బృందం వాహనాన్ని ఆమోదిస్తుంది.',
  ),
  (
    RegExp(r'^A separate fee of (₹\S+) applies to download the (.+) PDF for (.+)\.$'),
    (Match x) => '${x[3]} కు ${x[2]} PDF డౌన్‌లోడ్ చేయడానికి వేరుగా ${x[1]} ఫీజు ఉంటుంది.',
  ),
  (RegExp(r'^A fee of (₹\S+) applies to download the RC PDF for (.+)\.$'), (Match x) => '${x[2]} కు RC PDF డౌన్‌లోడ్ చేయడానికి ${x[1]} ఫీజు ఉంటుంది.'),
  (
    RegExp(r'^Enter any vehicle registration number to generate its RC and save it to your table below\. Download charge: (₹\S+) per RC\.$'),
    (Match x) => 'ఏ వాహన రిజిస్ట్రేషన్ నంబర్ అయినా నమోదు చేసి RC పొందండి, అది కింద మీ జాబితాలో సేవ్ అవుతుంది. డౌన్‌లోడ్ ఛార్జీ: ప్రతి RC కు ${x[1]}.',
  ),
  (RegExp(r'^RC generated for (.+)\. Tap the row to download\.$'), (Match x) => '${x[1]} కు RC సిద్ధమైంది. డౌన్‌లోడ్ చేయడానికి ఆ వరుసను నొక్కండి.'),
  (
    RegExp(
      r'^Fines are paid directly to the traffic department on the official e-Challan website \(echallan\.parivahan\.gov\.in\)\. '
      r'Search for challan (.+) or your vehicle number there\.\n\nAfter you pay, come back and tap "Check" to refresh the status here\.$',
    ),
    (Match x) =>
        'జరిమానాలు అధికారిక ఇ-చలాన్ వెబ్‌సైట్ (echallan.parivahan.gov.in) లో నేరుగా ట్రాఫిక్ శాఖకు చెల్లించాలి. అక్కడ చలాన్ ${x[1]} లేదా మీ వాహన నంబర్‌తో వెతకండి.\n\n'
        'చెల్లించిన తర్వాత ఇక్కడికి వచ్చి స్థితి కోసం "చెక్ చేయండి" నొక్కండి.',
  ),
  (
    RegExp(r'^(.+) — paid and with our team\. We will update you as it moves along\.$'),
    (Match x) => '${x[1]!.split(', ').map(tr).join(', ')} — చెల్లించారు, మా బృందం వద్ద ఉంది. పురోగతిని మీకు తెలియజేస్తాం.',
  ),
  (RegExp(r'^(.+\S) +$'), (Match x) => tr(x[1]!)),
  (RegExp(r'^(.+) Charges$'), (Match x) => '${x[1]} ఛార్జీలు'),
  (RegExp(r'^Challan no\. (.+)$'), (Match x) => 'చలాన్ నం. ${x[1]}'),
  (RegExp(r'^Challan (.+)$'), (Match x) => 'చలాన్ ${x[1]}'),
  (RegExp(r'^issued (.+)$'), (Match x) => '${x[1]} న జారీ'),
  (RegExp(r'^due (.+)$'), (Match x) => 'గడువు ${x[1]}'),
  (RegExp(r'^Customer: (.+)$'), (Match x) => 'కస్టమర్: ${x[1]}'),
  (RegExp(r'^Reference (.+)$'), (Match x) => 'రిఫరెన్స్ ${x[1]}'),
  (RegExp(r'^Payment ([A-Za-z0-9_\-/]+)$'), (Match x) => 'చెల్లింపు ${x[1]}'),
  (RegExp(r'^UPI ID: (.+)$'), (Match x) => 'UPI ID: ${x[1]}'),
  (RegExp(r'^Bank: (.+)$'), (Match x) => 'బ్యాంక్: ${x[1]}'),
  (RegExp(r'^A/C: (.+)$'), (Match x) => 'ఖాతా: ${x[1]}'),
  (RegExp(r'^Bal (₹.+)$'), (Match x) => 'బ్యాలెన్స్ ${x[1]}'),
  (RegExp(r'^Verified on Vahan (.+)$'), (Match x) => '${x[1]} న వాహన్‌లో ధృవీకరించబడింది'),
  (RegExp(r'^Clear (.+)$'), (Match x) => '${tr(x[1]!)} తొలగించండి'),
  (RegExp(r'^Notifications, (\d+) unread$'), (Match x) => 'నోటిఫికేషన్లు, ${x[1]} చదవనివి'),
  (RegExp(r'^Please fill this in \(at least (\d+) characters\)\.$'), (Match x) => 'దయచేసి ఇది నింపండి (కనీసం ${x[1]} అక్షరాలు).'),
  // Server messages with numbers or names.
  (
    RegExp(r'^Insufficient wallet balance\. Top up at least (₹\S+) to pay from wallet\.$'),
    (Match x) => 'వాలెట్‌లో బ్యాలెన్స్ సరిపోదు. వాలెట్ నుండి చెల్లించడానికి కనీసం ${x[1]} జోడించండి.',
  ),
  (RegExp(r'^Pay (₹\S+) to download this (.+) (?:document|PDF)\.$'), (Match x) => 'ఈ ${x[2]} డౌన్‌లోడ్ చేయడానికి ${x[1]} చెల్లించండి.'),
  (
    RegExp(r'^(.+) renewal is already being processed for this vehicle\.$'),
    (Match x) => 'ఈ వాహనానికి ${x[1]!.split(', ').map(tr).join(', ')} రెన్యువల్ ఇప్పటికే ప్రాసెస్‌లో ఉంది.',
  ),
  (
    RegExp(r'^Upload the (.+) for this vehicle first\. Our team checks them before renewing\.$'),
    (Match x) => 'ముందుగా ఈ వాహనానికి ${tr(x[1]!)} అప్‌లోడ్ చేయండి. రెన్యువల్ ముందు మా బృందం వాటిని పరిశీలిస్తుంది.',
  ),
  (RegExp(r'^(.+) is too large \((\d+) KB\)\. The limit is (\d+) KB\.$'), (Match x) => '${tr(x[1]!)} చాలా పెద్దది (${x[2]} KB). పరిమితి ${x[3]} KB.'),
  (RegExp(r'^(.+) must be a JPG image\.$'), (Match x) => '${tr(x[1]!)} JPG చిత్రం అయి ఉండాలి.'),
  (RegExp(r'^Choose a (.+) \(JPG\)\.$'), (Match x) => '${tr(x[1]!)} (JPG) ఎంచుకోండి.'),
  (RegExp(r'^Choose a new password with at least (\d+) characters\.$'), (Match x) => 'కనీసం ${x[1]} అక్షరాలతో కొత్త పాస్‌వర్డ్ ఎంచుకోండి.'),
  (RegExp(r'^Password must be at least (\d+) characters(?: long)?\.$'), (Match x) => 'పాస్‌వర్డ్ కనీసం ${x[1]} అక్షరాలు ఉండాలి.'),
  (RegExp(r'^No RC details found for (.+)\.$'), (Match x) => '${x[1]} కు RC వివరాలు దొరకలేదు.'),
  (RegExp(r'^No driving licence details found for (.+)\.$'), (Match x) => '${x[1]} కు డ్రైవింగ్ లైసెన్స్ వివరాలు దొరకలేదు.'),
  (
    RegExp(r'^Vahan returned no RC details for (.+)\. Check the number, or fill in the details by hand\.$'),
    (Match x) => 'వాహన్‌లో ${x[1]} కు RC వివరాలు లేవు. నంబర్ సరిచూడండి, లేదా వివరాలు మీరే నమోదు చేయండి.',
  ),
  (RegExp(r'^Vahan returned no RC details for (.+)\.$'), (Match x) => 'వాహన్‌లో ${x[1]} కు RC వివరాలు లేవు.'),
  (
    RegExp(r'^Vahan returned no licence details for (.+)\. Check the number and date of birth\.$'),
    (Match x) => 'వాహన్‌లో ${x[1]} కు లైసెన్స్ వివరాలు లేవు. నంబర్ మరియు పుట్టిన తేదీ సరిచూడండి.',
  ),
  (RegExp(r'^Vahan lookup failed: (.+)$'), (Match x) => 'వాహన్ సమాచారం పొందలేకపోయాం: ${x[1]}'),
  (RegExp(r'^PeriOne could not complete the lookup: (.+)$'), (Match x) => 'సమాచారం పొందలేకపోయాం: ${x[1]}'),
  (RegExp(r'^(.+) is not available right now\.$'), (Match x) => '${tr(x[1]!)} ప్రస్తుతం అందుబాటులో లేదు.'),
  (RegExp(r'^This vehicle has no (.+) mobile number\.$'), (Match x) => 'ఈ వాహనానికి ${x[1]} మొబైల్ నంబర్ లేదు.'),
  (RegExp(r'^Incorrect verification code\.(.*)$'), (Match x) => 'ధృవీకరణ కోడ్ తప్పు.${x[1]}'),
  (RegExp(r'^Hello, (.+)!$'), (Match x) => 'నమస్కారం, ${x[1]}!'),
  (RegExp(r'^Expires in (\d+) days?$'), (Match x) => '${_inDays(x[1]!)} గడువు ముగుస్తుంది'),
  (RegExp(r'^Expired (\d+) days? ago$'), (Match x) => '${_daysAgo(x[1]!)} గడువు ముగిసింది'),
  (RegExp(r'^Expired today$'), (Match x) => 'ఈ రోజు గడువు ముగిసింది'),
  (RegExp(r'^Due in (\d+) days?$'), (Match x) => '${_inDays(x[1]!)} గడువు'),
  (RegExp(r'^Expiring \((\d+) days?\)$'), (Match x) => 'గడువు దగ్గర (${_days(x[1]!)})'),
  (RegExp(r'^(\d+) documents? expired$'), (Match x) => '${x[1]} పత్రాల గడువు ముగిసింది'),
  (RegExp(r'^(\d+) documents? due soon$'), (Match x) => '${x[1]} పత్రాల గడువు దగ్గరలో ఉంది'),
  (RegExp(r'^(\d+) verified$'), (Match x) => '${x[1]} ధృవీకరించబడింది'),
  (RegExp(r'^(\d+) being checked$'), (Match x) => '${x[1]} పరిశీలనలో'),
  (RegExp(r'^(\d+) to upload$'), (Match x) => '${x[1]} అప్‌లోడ్ చేయాలి'),
  (RegExp(r'^Verified for your vehicle\. Tap to view anytime\.$'), (Match x) => 'మీ వాహనానికి ధృవీకరించబడింది. ఎప్పుడైనా చూడటానికి నొక్కండి.'),
  (RegExp(r'^Verified for all (\d+) vehicles\. Tap to view anytime\.$'), (Match x) => 'మీ ${x[1]} వాహనాలకూ ధృవీకరించబడింది. ఎప్పుడైనా చూడటానికి నొక్కండి.'),
  (RegExp(r'^Verified by JMR on (.+)$'), (Match x) => '${x[1]} న JMR ధృవీకరించింది'),
  (RegExp(r'^Uploaded (.+)\. Our team is checking it\.$'), (Match x) => '${x[1]} న అప్‌లోడ్ చేశారు. మా బృందం పరిశీలిస్తోంది.'),
  (RegExp(r'^JMR: (.+)$'), (Match x) => 'JMR: ${x[1]}'),
  (RegExp(r'^\+ (\d+) more$'), (Match x) => '+ మరో ${x[1]}'),
  (RegExp(r'^Pay (₹.+)$'), (Match x) => '${x[1]} చెల్లించండి'),
  (RegExp(r'^(₹\S+) Due$'), (Match x) => '${x[1]} బాకీ'),
  (RegExp(r'^Submit and pay (.+)$'), (Match x) => 'సమర్పించి ${x[1]} చెల్లించండి'),
  (RegExp(r'^Waiting for confirmation: (.+)$'), (Match x) => 'నిర్ధారణ కోసం వేచి ఉంది: ${x[1]}'),
  (RegExp(r'^Total due (.+)$'), (Match x) => 'మొత్తం బాకీ ${x[1]}'),
  (RegExp(r'^Available balance: (.+)$'), (Match x) => 'అందుబాటులో ఉన్న బ్యాలెన్స్: ${x[1]}'),
  (RegExp(r'^Requested (.+)$'), (Match x) => '${x[1]} న అభ్యర్థించారు'),
  (RegExp(r'^Status: (.+)$'), (Match x) => 'స్థితి: ${tr(x[1]!)}'),
  (RegExp(r'^Renew now \((\d+)\)$'), (Match x) => 'ఇప్పుడే రెన్యువల్ (${x[1]})'),
  (RegExp(r'^Pending challans \((\d+)\)$'), (Match x) => 'పెండింగ్ చలాన్లు (${x[1]})'),
  (RegExp(r'^Paid and closed \((\d+)\)$'), (Match x) => 'చెల్లించి ముగిసినవి (${x[1]})'),
  (RegExp(r'^Renewal processing \((\d+)\)$'), (Match x) => 'రెన్యువల్ ప్రాసెస్‌లో (${x[1]})'),
  (RegExp(r'^Processing \((\d+)\)$'), (Match x) => 'ప్రాసెస్‌లో (${x[1]})'),
  (RegExp(r'^No fines found for (.+)\.$'), (Match x) => '${x[1]} కు జరిమానాలు లేవు.'),
  (RegExp(r'^Renew documents for (.+)$'), (Match x) => '${x[1]} పత్రాల రెన్యువల్'),
  (RegExp(r'^(.+) uploaded\. Our team will check it\.$'), (Match x) => '${tr(x[1]!)} అప్‌లోడ్ అయింది. మా బృందం పరిశీలిస్తుంది.'),
  (RegExp(r'^Documents are available after your vehicle is approved\. Current status: (.+)\.$'),
      (Match x) => 'మీ వాహనం ఆమోదం పొందిన తర్వాత పత్రాలు అందుబాటులో ఉంటాయి. ప్రస్తుత స్థితి: ${tr(x[1]!)}.'),
  (RegExp(r'^(.+) renewal$'), (Match x) => '${tr(x[1]!)} రెన్యువల్'),
  (RegExp(r'^(\d+) min ago$'), (Match x) => '${x[1]} నిమిషాల క్రితం'),
  (RegExp(r'^(\d+) h ago$'), (Match x) => '${x[1]} గంటల క్రితం'),
  (RegExp(r'^(\d+) d ago$'), (Match x) => '${x[1]} రోజుల క్రితం'),
];

const Map<String, String> _te = <String, String>{
  // Navigation and headers
  'Home': 'హోమ్',
  'Vehicles': 'వాహనాలు',
  'Challans': 'చలాన్లు',
  'Payments': 'చెల్లింపులు',
  'Profile': 'ప్రొఫైల్',
  'My vehicles': 'నా వాహనాలు',
  'e-Challan tracker': 'ఇ-చలాన్ ట్రాకర్',
  'Drive safe · Stay compliant': 'సురక్షితంగా నడపండి · నిబంధనలు పాటించండి',
  'Services': 'సేవలు',
  'Notifications': 'నోటిఫికేషన్లు',
  'Settings': 'సెట్టింగ్‌లు',
  'Logout': 'లాగ్ అవుట్',
  'Log out?': 'లాగ్ అవుట్ చేయాలా?',
  'You will need to sign in again to see your vehicles.': 'మీ వాహనాలను చూడటానికి మళ్ళీ సైన్ ఇన్ చేయాలి.',
  'Language': 'భాష',
  'Terms & policies': 'నిబంధనలు & విధానాలు',
  'Terms and conditions': 'నిబంధనలు మరియు షరతులు',
  'Privacy policy': 'గోప్యతా విధానం',
  'Refund and cancellation policy': 'రీఫండ్ మరియు రద్దు విధానం',
  'Help & support': 'సహాయం & మద్దతు',

  // Home
  'Add your first vehicle': 'మీ మొదటి వాహనాన్ని జోడించండి',
  'We track insurance, fitness, PUC, tax and permits, and remind you before they expire.':
      'ఇన్సూరెన్స్, ఫిట్‌నెస్, PUC, ట్యాక్స్, పర్మిట్ల గడువులను మేము గమనించి, ముగిసే ముందే మీకు గుర్తు చేస్తాం.',
  'Renew now to stay road-legal and avoid fines.': 'జరిమానాలు రాకుండా ఇప్పుడే రెన్యువల్ చేయించండి.',
  'Due in the next 30 days. Renew early with JMR.': 'రాబోయే 30 రోజుల్లో గడువు. JMR తో ముందుగానే రెన్యువల్ చేయించండి.',
  'All documents are up to date': 'అన్ని పత్రాలు చెల్లుబాటులో ఉన్నాయి',
  'Reminders are on. We will alert you before anything expires.': 'రిమైండర్లు ఆన్‌లో ఉన్నాయి. గడువు ముగిసే ముందే మీకు తెలియజేస్తాం.',
  'Vehicle': 'వాహనం',
  'Need renewal': 'రెన్యువల్ కావాలి',
  'Open challans': 'పెండింగ్ చలాన్లు',
  'Add vehicle': 'వాహనం జోడించండి',
  'RC card': 'RC కార్డ్',
  'Licence card': 'లైసెన్స్ కార్డ్',
  'Documents': 'పత్రాలు',
  'Price list': 'ధరల జాబితా',
  'Invite friends': 'స్నేహితులను ఆహ్వానించండి',
  'JMR Wallet': 'JMR వాలెట్',
  'Pay for RC & licence cards and registration in one tap.': 'RC, లైసెన్స్ కార్డులు, రిజిస్ట్రేషన్‌కు ఒక్క ట్యాప్‌తో చెల్లించండి.',
  'Add money': 'డబ్బు జోడించండి',
  'Add Money': 'డబ్బు జోడించండి',
  'Upcoming renewals': 'రాబోయే రెన్యువల్స్',
  'Nothing due in the next 45 days.': 'రాబోయే 45 రోజుల్లో ఏ గడువూ లేదు.',
  'Add your first vehicle to track insurance, fitness, PUC, tax and permit dates.':
      'ఇన్సూరెన్స్, ఫిట్‌నెస్, PUC, ట్యాక్స్, పర్మిట్ తేదీలను ట్రాక్ చేయడానికి మీ మొదటి వాహనాన్ని జోడించండి.',
  'Renew': 'రెన్యువల్',
  'Renew now': 'ఇప్పుడే రెన్యువల్',
  'Vehicle submitted. We will review it shortly.': 'వాహనం సమర్పించబడింది. త్వరలో పరిశీలిస్తాం.',
  'OFFER': 'ఆఫర్',
  'Tap to see the offer.': 'ఆఫర్ చూడటానికి నొక్కండి.',
  'View offer': 'ఆఫర్ చూడండి',

  // Support
  'Need help?': 'సహాయం కావాలా?',
  'Talk to the JMR team about renewals and documents.': 'రెన్యువల్స్ మరియు పత్రాల గురించి JMR బృందంతో మాట్లాడండి.',
  'JMR team': 'JMR బృందం',
  'Call': 'కాల్',
  'WhatsApp': 'వాట్సాప్',
  'Send us a message': 'మాకు సందేశం పంపండి',
  'Join the JMR WhatsApp group for updates and offers': 'అప్‌డేట్లు, ఆఫర్ల కోసం JMR వాట్సాప్ గ్రూప్‌లో చేరండి',
  'All contact options': 'అన్ని సంప్రదింపు మార్గాలు',
  'Contact JMR': 'JMR ను సంప్రదించండి',
  'Call us': 'మాకు కాల్ చేయండి',
  'Chat on WhatsApp': 'వాట్సాప్‌లో చాట్ చేయండి',
  'WhatsApp group': 'వాట్సాప్ గ్రూప్',
  'Updates, offers and renewal news': 'అప్‌డేట్లు, ఆఫర్లు, రెన్యువల్ వార్తలు',
  'WhatsApp channel': 'వాట్సాప్ ఛానెల్',
  'Follow JMR announcements': 'JMR ప్రకటనలను ఫాలో అవ్వండి',
  'Email': 'ఈమెయిల్',
  'Could not open the link on this device.': 'ఈ ఫోన్‌లో లింక్ తెరవలేకపోయాం.',

  // C-book
  'C-book': 'C-బుక్',
  'C-book (RC book)': 'C-బుక్ (RC బుక్)',
  'Upload': 'అప్‌లోడ్',
  'View': 'చూడండి',
  'Replace': 'మార్చండి',
  'Upload again': 'మళ్ళీ అప్‌లోడ్ చేయండి',
  'Verified': 'ధృవీకరించబడింది',
  'Checking': 'పరిశీలనలో',
  'Not uploaded': 'అప్‌లోడ్ చేయలేదు',
  'Not uploaded yet.': 'ఇంకా అప్‌లోడ్ చేయలేదు.',
  'Verified by JMR': 'JMR ధృవీకరించింది',
  'Please upload a clearer photo.': 'దయచేసి మరింత స్పష్టమైన ఫోటో అప్‌లోడ్ చేయండి.',
  'Add a vehicle first. Then upload its C-book here.': 'ముందుగా వాహనాన్ని జోడించండి. తర్వాత దాని C-బుక్ ఇక్కడ అప్‌లోడ్ చేయండి.',
  'Upload a clear photo of the RC book page with the vehicle and owner details. Our team verifies it, and it stays here for you to open anytime. PUC and road tax renewals need a verified or uploaded C-book.':
      'వాహనం మరియు యజమాని వివరాలు ఉన్న RC బుక్ పేజీ స్పష్టమైన ఫోటోను అప్‌లోడ్ చేయండి. మా బృందం దాన్ని ధృవీకరిస్తుంది, మీరు ఎప్పుడైనా ఇక్కడ తెరవవచ్చు. PUC, రోడ్ ట్యాక్స్ రెన్యువల్స్‌కు C-బుక్ తప్పనిసరి.',
  'A clear photo of the RC book page with the vehicle and owner details.': 'వాహనం మరియు యజమాని వివరాలు ఉన్న RC బుక్ పేజీ స్పష్టమైన ఫోటో.',
  'Upload before renewing': 'రెన్యువల్ ముందు అప్‌లోడ్ చేయండి',
  'Later': 'తర్వాత',

  // Price list and policies
  "These are JMR's charges in the app. Traffic fines are paid on the government e-Challan site.":
      'ఇవి యాప్‌లో JMR ఛార్జీలు. ట్రాఫిక్ జరిమానాలు ప్రభుత్వ ఇ-చలాన్ సైట్‌లో చెల్లించాలి.',
  'Document renewals': 'పత్రాల రెన్యువల్స్',
  'Cards & registration': 'కార్డులు & రిజిస్ట్రేషన్',
  'RC card download': 'RC కార్డ్ డౌన్‌లోడ్',
  'Licence card download': 'లైసెన్స్ కార్డ్ డౌన్‌లోడ్',
  'Vehicle registration with JMR': 'JMR లో వాహన రిజిస్ట్రేషన్',
  'Per vehicle': 'ప్రతి వాహనానికి',
  'Once per vehicle': 'ప్రతి వాహనానికి ఒకసారి',
  'Free': 'ఉచితం',
  'No renewal charges set yet.': 'రెన్యువల్ ఛార్జీలు ఇంకా నిర్ణయించలేదు.',

  // Documents (vehicle documents and their states)
  'Insurance': 'ఇన్సూరెన్స్',
  'State permit': 'స్టేట్ పర్మిట్',
  'National permit': 'నేషనల్ పర్మిట్',
  'Fitness (FC)': 'ఫిట్‌నెస్ (FC)',
  'Fitness': 'ఫిట్‌నెస్',
  'Fitness certificate': 'ఫిట్‌నెస్ సర్టిఫికేట్',
  'Road tax': 'రోడ్ ట్యాక్స్',
  'PUC': 'PUC',
  'PUC certificate': 'PUC సర్టిఫికేట్',
  'Pollution (PUC)': 'కాలుష్య ధృవపత్రం (PUC)',
  'Permit': 'పర్మిట్',
  'Valid': 'చెల్లుబాటులో ఉంది',
  'Expired': 'గడువు ముగిసింది',
  'Expiring soon': 'గడువు దగ్గర',
  'Expires today': 'ఈ రోజు గడువు ముగుస్తుంది',
  'Not on file': 'నమోదు కాలేదు',
  'No dates': 'తేదీలు లేవు',
  'Date not on file': 'తేదీ నమోదు కాలేదు',
  'Lifetime': 'జీవితకాలం',
  'Lifetime (LTT)': 'జీవితకాలం (LTT)',
  'Lifetime tax (LTT)': 'జీవితకాల ట్యాక్స్ (LTT)',
  'Road tax is lifetime (LTT)': 'రోడ్ ట్యాక్స్ జీవితకాలం (LTT)',
  'Renewal processing': 'రెన్యువల్ ప్రాసెస్‌లో',
  'Renewal in process': 'రెన్యువల్ ప్రాసెస్‌లో',
  'Processing': 'ప్రాసెస్‌లో',
  'Payment verifying': 'చెల్లింపు ధృవీకరణలో',
  'In progress': 'పురోగతిలో',
  'Renewed': 'రెన్యువల్ అయింది',
  'Declined': 'తిరస్కరించబడింది',
  'Paid': 'చెల్లించారు',
  'Official Documents': 'అధికారిక పత్రాలు',
  'RC (Registration Certificate)': 'RC (రిజిస్ట్రేషన్ సర్టిఫికేట్)',
  'DL (Driving Licence)': 'DL (డ్రైవింగ్ లైసెన్స్)',
  'Download RC': 'RC డౌన్‌లోడ్',
  'Download DL': 'DL డౌన్‌లోడ్',
  'No DL': 'DL లేదు',
  'Unavailable': 'అందుబాటులో లేదు',
  'Select RC or DL below to pay and download the official digital card PDF (paid separately for RC and DL).':
      'చెల్లించి డిజిటల్ కార్డ్ PDF డౌన్‌లోడ్ చేయడానికి కింద RC లేదా DL ఎంచుకోండి (RC, DL కు వేర్వేరుగా చెల్లించాలి).',
  'Available once our team approves this vehicle.': 'మా బృందం ఈ వాహనాన్ని ఆమోదించిన తర్వాత అందుబాటులో ఉంటుంది.',
  'Add a vehicle to see its documents here.': 'పత్రాలు ఇక్కడ చూడటానికి వాహనాన్ని జోడించండి.',
  'Our team is checking this vehicle. JMR summaries appear here once it is approved.':
      'మా బృందం ఈ వాహనాన్ని పరిశీలిస్తోంది. ఆమోదం తర్వాత JMR వివరాలు ఇక్కడ కనిపిస్తాయి.',
  'Registration fee not paid. Pay it to get this vehicle approved.': 'రిజిస్ట్రేషన్ ఫీజు చెల్లించలేదు. వాహనం ఆమోదం కోసం చెల్లించండి.',
  'Fee unpaid': 'ఫీజు చెల్లించలేదు',
  'Pending approval': 'ఆమోదం పెండింగ్‌లో ఉంది',
  'Not approved': 'ఆమోదించలేదు',
  'Document expiry timeline': 'పత్రాల గడువు కాలక్రమం',
  'All documents': 'అన్ని పత్రాలు',

  // Vehicles
  'Vehicle details': 'వాహన వివరాలు',
  'All vehicle details': 'అన్ని వాహన వివరాలు',
  'Vehicle number': 'వాహన నంబర్',
  'Vehicle no.': 'వాహన నం.',
  'Vehicle No': 'వాహన నం.',
  'Enter vehicle number': 'వాహన నంబర్ నమోదు చేయండి',
  'Owner': 'యజమాని',
  'Owner name': 'యజమాని పేరు',
  'Owner name *': 'యజమాని పేరు *',
  'Mobile': 'మొబైల్',
  'Mobile number': 'మొబైల్ నంబర్',
  'Mobile number *': 'మొబైల్ నంబర్ *',
  'Alternate mobile': 'ప్రత్యామ్నాయ మొబైల్',
  'Alternate mobile (optional)': 'ప్రత్యామ్నాయ మొబైల్ (ఐచ్ఛికం)',
  'Maker / model': 'తయారీదారు / మోడల్',
  'Model': 'మోడల్',
  'Fuel': 'ఇంధనం',
  'Vehicle class': 'వాహన తరగతి',
  'Registration date': 'రిజిస్ట్రేషన్ తేదీ',
  'Registering authority': 'రిజిస్ట్రేషన్ అధికారి',
  'Registration details (RC)': 'రిజిస్ట్రేషన్ వివరాలు (RC)',
  'Insurance and validity': 'ఇన్సూరెన్స్ మరియు చెల్లుబాటు',
  'Insurance valid until': 'ఇన్సూరెన్స్ చెల్లుబాటు తేదీ',
  'Fitness valid until': 'ఫిట్‌నెస్ చెల్లుబాటు తేదీ',
  'PUC valid until': 'PUC చెల్లుబాటు తేదీ',
  'Road tax valid until': 'రోడ్ ట్యాక్స్ చెల్లుబాటు తేదీ',
  'State permit valid until': 'స్టేట్ పర్మిట్ చెల్లుబాటు తేదీ',
  'National permit valid until': 'నేషనల్ పర్మిట్ చెల్లుబాటు తేదీ',
  'Search by vehicle number or owner': 'వాహన నంబర్ లేదా యజమాని పేరుతో వెతకండి',
  'Clear search': 'శోధన తొలగించండి',
  'No vehicles match your search.': 'మీ శోధనకు సరిపడే వాహనాలు లేవు.',
  'No vehicles yet. Tap "Add vehicle" to track its documents.': 'ఇంకా వాహనాలు లేవు. పత్రాలను ట్రాక్ చేయడానికి "వాహనం జోడించండి" నొక్కండి.',
  'Swipe a vehicle left to renew a document.': 'పత్రం రెన్యువల్ కోసం వాహనాన్ని ఎడమకు స్వైప్ చేయండి.',
  'Verify on Vahan': 'వాహన్‌లో ధృవీకరించండి',
  'Re-verify on Vahan': 'వాహన్‌లో మళ్ళీ ధృవీకరించండి',
  'Fetch Vahan details': 'వాహన్ వివరాలు పొందండి',
  'Fetching...': 'పొందుతున్నాం...',
  'Enter details myself': 'వివరాలు నేనే నమోదు చేస్తాను',
  'Submit vehicle': 'వాహనం సమర్పించండి',
  'Submit for review': 'పరిశీలనకు సమర్పించండి',
  'Our team checks new vehicles before downloads are available.': 'డౌన్‌లోడ్‌లకు ముందు మా బృందం కొత్త వాహనాలను పరిశీలిస్తుంది.',
  'Expiry reminders go to this mobile number on WhatsApp/SMS.': 'గడువు రిమైండర్లు ఈ మొబైల్ నంబర్‌కు వాట్సాప్/SMS ద్వారా వస్తాయి.',
  'Enter a valid vehicle registration number.': 'సరైన వాహన రిజిస్ట్రేషన్ నంబర్ నమోదు చేయండి.',
  'Enter the registered owner name.': 'నమోదైన యజమాని పేరు నమోదు చేయండి.',
  'Select at least one document': 'కనీసం ఒక పత్రాన్ని ఎంచుకోండి',
  'Select the documents you wish to renew and continue to payment.': 'రెన్యువల్ చేయాల్సిన పత్రాలను ఎంచుకుని చెల్లింపుకు కొనసాగండి.',
  'Documents marked Processing are already paid for and with our team. Select others to renew.':
      '"ప్రాసెస్‌లో" అని ఉన్న పత్రాలకు ఇప్పటికే చెల్లించారు, అవి మా బృందం వద్ద ఉన్నాయి. మిగతావి ఎంచుకోండి.',
  'This renewal is complete.': 'ఈ రెన్యువల్ పూర్తయింది.',
  'This renewal was declined. You can request it again.': 'ఈ రెన్యువల్ తిరస్కరించబడింది. మళ్ళీ అభ్యర్థించవచ్చు.',
  'You will get a notification when the status changes.': 'స్థితి మారినప్పుడు మీకు నోటిఫికేషన్ వస్తుంది.',

  // Challans
  'Check': 'చెక్ చేయండి',
  'Check now': 'ఇప్పుడే చెక్ చేయండి',
  'Check fines': 'జరిమానాలు చూడండి',
  'Checking...': 'చెక్ చేస్తున్నాం...',
  'Checking…': 'చెక్ చేస్తున్నాం…',
  'Open e-Challan site': 'ఇ-చలాన్ సైట్ తెరవండి',
  'Pay on the e-Challan site': 'ఇ-చలాన్ సైట్‌లో చెల్లించండి',
  'No pending fines. Tap "Check" to look up the latest.': 'పెండింగ్ జరిమానాలు లేవు. తాజా సమాచారం కోసం "చెక్ చేయండి" నొక్కండి.',
  'Add a vehicle first. You can check fines for vehicles in your account.': 'ముందుగా వాహనాన్ని జోడించండి. మీ ఖాతాలోని వాహనాలకు జరిమానాలు చూడవచ్చు.',

  // Payments and wallet
  'Paid to JMR': 'JMR కు చెల్లించినది',
  'Pay JMR service fee': 'JMR సేవా ఫీజు చెల్లించండి',
  'Renewal requests': 'రెన్యువల్ అభ్యర్థనలు',
  'Payment history': 'చెల్లింపుల చరిత్ర',
  'No payments yet.': 'ఇంకా చెల్లింపులు లేవు.',
  'Registration fee': 'రిజిస్ట్రేషన్ ఫీజు',
  'Service fee': 'సేవా ఫీజు',
  'JMR service fee': 'JMR సేవా ఫీజు',
  'RC download': 'RC డౌన్‌లోడ్',
  'DL download': 'DL డౌన్‌లోడ్',
  'Add a vehicle first. Payments are linked to a vehicle.': 'ముందుగా వాహనాన్ని జోడించండి. చెల్లింపులు వాహనానికి అనుసంధానమై ఉంటాయి.',
  'Which vehicle is this payment for?': 'ఈ చెల్లింపు ఏ వాహనానికి?',
  'Payment checkout': 'చెల్లింపు',
  'Order summary': 'ఆర్డర్ సారాంశం',
  'Total amount': 'మొత్తం',
  'Total Amount': 'మొత్తం',
  'Payment method': 'చెల్లింపు విధానం',
  'Proceed to pay': 'చెల్లింపుకు కొనసాగండి',
  'Pay now': 'ఇప్పుడే చెల్లించండి',
  'Pay Online': 'ఆన్‌లైన్‌లో చెల్లించండి',
  'UPI, card or net banking': 'UPI, కార్డ్ లేదా నెట్ బ్యాంకింగ్',
  'Pay from JMR Wallet': 'JMR వాలెట్ నుండి చెల్లించండి',
  'Paid from JMR Wallet!': 'JMR వాలెట్ నుండి చెల్లించారు!',
  'Manual UPI / bank transfer': 'మాన్యువల్ UPI / బ్యాంక్ ట్రాన్స్‌ఫర్',
  'Manual UPI / Bank': 'మాన్యువల్ UPI / బ్యాంక్',
  'Pay with a UPI app': 'UPI యాప్‌తో చెల్లించండి',
  'Open a UPI app': 'UPI యాప్ తెరవండి',
  'Other UPI app': 'ఇతర UPI యాప్',
  'Copy UPI ID': 'UPI ID కాపీ చేయండి',
  'UPI ID copied.': 'UPI ID కాపీ అయింది.',
  'Payment successful': 'చెల్లింపు విజయవంతమైంది',
  'Payment not completed': 'చెల్లింపు పూర్తి కాలేదు',
  'Payment received. Our team is processing this renewal.': 'చెల్లింపు అందింది. మా బృందం ఈ రెన్యువల్ చేస్తోంది.',
  'Payment received. Your renewal is queued with our team.': 'చెల్లింపు అందింది. మీ రెన్యువల్ మా బృందం వద్ద వరుసలో ఉంది.',
  'Thank you. Your payment is confirmed and our team will start on it.': 'ధన్యవాదాలు. మీ చెల్లింపు నిర్ధారించబడింది, మా బృందం పని ప్రారంభిస్తుంది.',
  'The payment did not go through or the link expired. No money was taken for this attempt.':
      'చెల్లింపు జరగలేదు లేదా లింక్ గడువు ముగిసింది. ఈ ప్రయత్నానికి డబ్బు తీసుకోలేదు.',
  'Waiting for payment': 'చెల్లింపు కోసం వేచి ఉంది',
  'Waiting for payment confirmation...': 'చెల్లింపు నిర్ధారణ కోసం వేచి ఉంది...',
  'Payment proof sent. We will confirm it shortly.': 'చెల్లింపు రుజువు పంపారు. త్వరలో నిర్ధారిస్తాం.',
  'We received your payment proof and are verifying it.': 'మీ చెల్లింపు రుజువు అందింది, ధృవీకరిస్తున్నాం.',
  'Payment receipt': 'చెల్లింపు రసీదు',
  'Download Receipt (PDF)': 'రసీదు డౌన్‌లోడ్ (PDF)',
  'Reference': 'రిఫరెన్స్',
  'Amount': 'మొత్తం',
  'Date': 'తేదీ',
  'Method': 'విధానం',
  'Status': 'స్థితి',
  'Paid on': 'చెల్లించిన తేదీ',
  'Top-up amount (INR)': 'టాప్-అప్ మొత్తం (INR)',
  'Min ₹10 · Max ₹50,000': 'కనీసం ₹10 · గరిష్ఠం ₹50,000',
  'Enter an amount between ₹10 and ₹50,000.': '₹10 నుండి ₹50,000 మధ్య మొత్తం నమోదు చేయండి.',
  'Available Wallet Balance': 'అందుబాటులో ఉన్న వాలెట్ బ్యాలెన్స్',
  'Wallet History': 'వాలెట్ చరిత్ర',
  'No wallet transactions yet.': 'ఇంకా వాలెట్ లావాదేవీలు లేవు.',
  'Wallet topped up successfully!': 'వాలెట్‌కు డబ్బు జమ అయింది!',
  'Use your wallet for instant ₹25 RC & DL PDF downloads without waiting.': 'వేచి ఉండకుండా ₹25 RC & DL PDF డౌన్‌లోడ్‌లకు వాలెట్ వాడండి.',
  'Submit UTR': 'UTR సమర్పించండి',
  'Manual top-up UTR submitted. Your wallet will be credited once approved.': 'UTR సమర్పించారు. ఆమోదం తర్వాత వాలెట్‌కు జమ అవుతుంది.',
  'UTR / Transaction Reference': 'UTR / లావాదేవీ రిఫరెన్స్',
  'Payment reference (UTR / transaction ID) *': 'చెల్లింపు రిఫరెన్స్ (UTR / లావాదేవీ ID) *',
  'Enter a valid UTR / transaction reference.': 'సరైన UTR / లావాదేవీ రిఫరెన్స్ నమోదు చేయండి.',
  'Attach screenshot (optional)': 'స్క్రీన్‌షాట్ జత చేయండి (ఐచ్ఛికం)',
  'Change screenshot': 'స్క్రీన్‌షాట్ మార్చండి',
  'Payments are not set up yet. Please contact JMR.': 'చెల్లింపులు ఇంకా ఏర్పాటు కాలేదు. దయచేసి JMR ను సంప్రదించండి.',
  'Open payment page again': 'చెల్లింపు పేజీ మళ్ళీ తెరవండి',
  'Finish paying on the payment page. This screen updates by itself once the bank confirms.':
      'చెల్లింపు పేజీలో చెల్లింపు పూర్తి చేయండి. బ్యాంక్ నిర్ధారించిన వెంటనే ఈ స్క్రీన్ అప్‌డేట్ అవుతుంది.',

  // Get RC and licence
  'Get RC': 'RC పొందండి',
  'Generated RC Table': 'తయారైన RCలు',
  'No generated RCs yet. Enter a vehicle number above to generate one.': 'ఇంకా RCలు లేవు. పైన వాహన నంబర్ నమోదు చేసి RC పొందండి.',
  'Could not open the RC download.': 'RC డౌన్‌లోడ్ తెరవలేకపోయాం.',
  'My driving licence': 'నా డ్రైవింగ్ లైసెన్స్',
  'Licence details': 'లైసెన్స్ వివరాలు',
  'Driving licence number *': 'డ్రైవింగ్ లైసెన్స్ నంబర్ *',
  'Date of birth': 'పుట్టిన తేదీ',
  'Date of birth (as on the licence) *': 'పుట్టిన తేదీ (లైసెన్స్‌లో ఉన్నట్లు) *',
  'Name on the licence': 'లైసెన్స్‌పై పేరు',
  'Save licence': 'లైసెన్స్ సేవ్ చేయండి',
  'Licence saved.': 'లైసెన్స్ సేవ్ అయింది.',
  'Photo and signature': 'ఫోటో మరియు సంతకం',
  'Passport-size photo': 'పాస్‌పోర్ట్ సైజు ఫోటో',
  'Signature': 'సంతకం',
  'Your signature': 'మీ సంతకం',
  'Photo saved.': 'ఫోటో సేవ్ అయింది.',
  'Signature saved.': 'సంతకం సేవ్ అయింది.',
  'Take a photo': 'ఫోటో తీయండి',
  'Choose from gallery': 'గ్యాలరీ నుండి ఎంచుకోండి',
  'Add a photo': 'ఫోటో జోడించండి',
  'Enter your driving licence number.': 'మీ డ్రైవింగ్ లైసెన్స్ నంబర్ నమోదు చేయండి.',
  'Choose your date of birth.': 'మీ పుట్టిన తేదీ ఎంచుకోండి.',
  'Choose your date of birth first.': 'ముందుగా మీ పుట్టిన తేదీ ఎంచుకోండి.',
  'Saved (not verified on Vahan)': 'సేవ్ అయింది (వాహన్‌లో ధృవీకరించలేదు)',
  'Save your licence above to get your Driving Licence Card.': 'డ్రైవింగ్ లైసెన్స్ కార్డ్ కోసం పైన మీ లైసెన్స్ సేవ్ చేయండి.',
  'Transport licence': 'ట్రాన్స్‌పోర్ట్ లైసెన్స్',

  // Profile and settings
  'Full name': 'పూర్తి పేరు',
  'Address': 'చిరునామా',
  'City': 'నగరం',
  'State': 'రాష్ట్రం',
  'PIN code': 'పిన్ కోడ్',
  'Save profile': 'ప్రొఫైల్ సేవ్ చేయండి',
  'Profile saved.': 'ప్రొఫైల్ సేవ్ అయింది.',
  'Save changes': 'మార్పులు సేవ్ చేయండి',
  'Change password': 'పాస్‌వర్డ్ మార్చండి',
  'Current password': 'ప్రస్తుత పాస్‌వర్డ్',
  'New password (12+ characters)': 'కొత్త పాస్‌వర్డ్ (12+ అక్షరాలు)',
  'Repeat new password': 'కొత్త పాస్‌వర్డ్ మళ్ళీ',
  'The new passwords do not match.': 'కొత్త పాస్‌వర్డ్‌లు సరిపోలలేదు.',
  'Reminders': 'రిమైండర్లు',
  'WhatsApp renewal reminders': 'వాట్సాప్ రెన్యువల్ రిమైండర్లు',
  'Notifications are off': 'నోటిఫికేషన్లు ఆఫ్‌లో ఉన్నాయి',
  'Allow notifications to get reminders before your documents expire.': 'పత్రాల గడువు ముగిసే ముందే రిమైండర్ల కోసం నోటిఫికేషన్లకు అనుమతి ఇవ్వండి.',
  'Allow': 'అనుమతించండి',
  'Mark all read': 'అన్నీ చదివినట్లు గుర్తించండి',
  'No notifications yet.': 'ఇంకా నోటిఫికేషన్లు లేవు.',
  'No updates yet.': 'ఇంకా అప్‌డేట్లు లేవు.',
  'Updates': 'అప్‌డేట్లు',

  // Common
  'Save': 'సేవ్',
  'Saving...': 'సేవ్ చేస్తున్నాం...',
  'Saving…': 'సేవ్ చేస్తున్నాం…',
  'Cancel': 'రద్దు చేయండి',
  'Confirm': 'నిర్ధారించండి',
  'Continue': 'కొనసాగండి',
  'Back': 'వెనుకకు',
  'Done': 'పూర్తయింది',
  'OK': 'సరే',
  'Change': 'మార్చండి',
  'Details': 'వివరాలు',
  'Download': 'డౌన్‌లోడ్',
  'Refresh': 'రిఫ్రెష్',
  'Review and pay': 'పరిశీలించి చెల్లించండి',
  'Review & pay': 'పరిశీలించి చెల్లించండి',
  'Review and submit': 'పరిశీలించి సమర్పించండి',
  'Submitting...': 'సమర్పిస్తున్నాం...',
  'Sending...': 'పంపుతున్నాం...',
  'Please wait...': 'దయచేసి వేచి ఉండండి...',
  'Opening...': 'తెరుస్తున్నాం...',
  'Try again': 'మళ్ళీ ప్రయత్నించండి',
  'Could not load this page.': 'ఈ పేజీని లోడ్ చేయలేకపోయాం.',
  'Something went wrong. Try again.': 'ఏదో పొరపాటు జరిగింది. మళ్ళీ ప్రయత్నించండి.',
  'Could not open the download.': 'డౌన్‌లోడ్ తెరవలేకపోయాం.',
  'Could not open the link.': 'లింక్ తెరవలేకపోయాం.',
  'Not set': 'సెట్ చేయలేదు',
  'All': 'అన్నీ',
  'Pending': 'పెండింగ్',
  'Approved': 'ఆమోదించబడింది',
  'Success': 'విజయవంతం',
  'Failed': 'విఫలమైంది',
  'Rejected': 'తిరస్కరించబడింది',
  'Completed': 'పూర్తయింది',
  'New': 'కొత్తది',
  'Assigned': 'కేటాయించబడింది',
};

/// Messages the JMR server sends (errors and confirmations) and the Help & support form.
const Map<String, String> _teServer = <String, String>{
  // Help & support form
  'Contact us': 'మమ్మల్ని సంప్రదించండి',
  'Questions about renewals, documents or your account.': 'రెన్యువల్స్, పత్రాలు లేదా మీ ఖాతా గురించి ప్రశ్నలు.',
  'Name': 'పేరు',
  'Phone (optional)': 'ఫోన్ (ఐచ్ఛికం)',
  'Subject': 'విషయం',
  'Message': 'సందేశం',
  'Send message': 'సందేశం పంపండి',
  'Thanks for reaching out. We will get back to you soon.': 'సంప్రదించినందుకు ధన్యవాదాలు. త్వరలో మీకు సమాధానం ఇస్తాం.',
  'Renew others': 'మిగతావి రెన్యువల్ చేయండి',
  'RC Download Charges': 'RC డౌన్‌లోడ్ ఛార్జీలు',
  'Upload JPG': 'JPG అప్‌లోడ్ చేయండి',
  'C-book (RC book) photo': 'C-బుక్ (RC బుక్) ఫోటో',

  // Sign-in and account
  'Sign in to continue.': 'కొనసాగడానికి సైన్ ఇన్ చేయండి.',
  'Your session has expired. Sign in again.': 'మీ సెషన్ ముగిసింది. మళ్ళీ సైన్ ఇన్ చేయండి.',
  'Verification session expired. Please sign in again.': 'ధృవీకరణ సెషన్ ముగిసింది. దయచేసి మళ్ళీ సైన్ ఇన్ చేయండి.',
  'You do not have access to this action.': 'ఈ చర్యకు మీకు అనుమతి లేదు.',
  'Current password is incorrect.': 'ప్రస్తుత పాస్‌వర్డ్ తప్పు.',
  'The new password must be at least 12 characters.': 'కొత్త పాస్‌వర్డ్ కనీసం 12 అక్షరాలు ఉండాలి.',
  'Another account already uses this email address.': 'ఈ ఈమెయిల్‌ను ఇప్పటికే మరో ఖాతా వాడుతోంది.',
  'Another account already uses this mobile number.': 'ఈ మొబైల్ నంబర్‌ను ఇప్పటికే మరో ఖాతా వాడుతోంది.',
  'Enter a valid 10-digit mobile number.': 'సరైన 10 అంకెల మొబైల్ నంబర్ నమోదు చేయండి.',
  'Enter a valid email address.': 'సరైన ఈమెయిల్ చిరునామా నమోదు చేయండి.',
  'Enter a valid name.': 'సరైన పేరు నమోదు చేయండి.',
  'Enter your full name.': 'మీ పూర్తి పేరు నమోదు చేయండి.',
  'Too many requests. Try again in a few minutes.': 'చాలా ఎక్కువ అభ్యర్థనలు. కొన్ని నిమిషాల తర్వాత ప్రయత్నించండి.',
  'Too many submissions. Please try again later.': 'చాలా ఎక్కువ సమర్పణలు. దయచేసి తర్వాత ప్రయత్నించండి.',
  'Too many attempts. Try again in an hour, or ask JMR to reset your password.':
      'చాలా ఎక్కువ ప్రయత్నాలు. గంట తర్వాత ప్రయత్నించండి, లేదా పాస్‌వర్డ్ రీసెట్ కోసం JMR ను అడగండి.',
  'Enter your name, a valid email, a subject, and a message of at least 10 characters.':
      'మీ పేరు, సరైన ఈమెయిల్, విషయం మరియు కనీసం 10 అక్షరాల సందేశం నమోదు చేయండి.',

  // Vehicles and Vahan
  'Enter a valid registration number.': 'సరైన రిజిస్ట్రేషన్ నంబర్ నమోదు చేయండి.',
  'Enter a valid registered owner name.': 'సరైన నమోదైన యజమాని పేరు నమోదు చేయండి.',
  'Enter a valid registration number and owner name.': 'సరైన రిజిస్ట్రేషన్ నంబర్ మరియు యజమాని పేరు నమోదు చేయండి.',
  'Provide a vehicle registration number or chassis number.': 'వాహన రిజిస్ట్రేషన్ నంబర్ లేదా ఛాసిస్ నంబర్ ఇవ్వండి.',
  'Add your driving licence first (Profile > My driving licence).': 'ముందుగా మీ డ్రైవింగ్ లైసెన్స్ జోడించండి (ప్రొఫైల్ > నా డ్రైవింగ్ లైసెన్స్).',
  'Tap "Verify on Vahan" first, then save.': 'ముందుగా "వాహన్‌లో ధృవీకరించండి" నొక్కి, తర్వాత సేవ్ చేయండి.',
  'Too many vehicle lookups. Try again later.': 'చాలా ఎక్కువ వాహన శోధనలు. తర్వాత ప్రయత్నించండి.',
  'Vehicle lookup is not set up yet.': 'వాహన సమాచార సేవ ఇంకా ఏర్పాటు కాలేదు.',
  'Vehicle lookup is not set up yet. Ask an administrator to turn on PeriOne.': 'వాహన సమాచార సేవ ఇంకా ఏర్పాటు కాలేదు. దయచేసి JMR ను సంప్రదించండి.',
  'Vehicle lookup is not set up yet. Fill in the details by hand, or ask an administrator to turn on PeriOne.':
      'వాహన సమాచార సేవ ఇంకా ఏర్పాటు కాలేదు. వివరాలు మీరే నమోదు చేయండి, లేదా JMR ను సంప్రదించండి.',
  'Vehicle not found in your account.': 'మీ ఖాతాలో ఈ వాహనం లేదు.',
  'Vehicle not found.': 'వాహనం దొరకలేదు.',
  'Vehicle not found or not approved.': 'వాహనం దొరకలేదు లేదా ఆమోదం పొందలేదు.',
  'Vehicle was not found or is not yet approved.': 'వాహనం దొరకలేదు లేదా ఇంకా ఆమోదం పొందలేదు.',
  'Approved vehicle not found.': 'ఆమోదం పొందిన వాహనం దొరకలేదు.',
  'Invalid vehicle.': 'చెల్లని వాహనం.',
  'Choose a vehicle.': 'వాహనాన్ని ఎంచుకోండి.',
  'Choose a vehicle for this payment.': 'ఈ చెల్లింపుకు వాహనాన్ని ఎంచుకోండి.',
  'Choose valid documents to renew.': 'రెన్యువల్‌కు సరైన పత్రాలు ఎంచుకోండి.',
  'This vehicle already has another open renewal for this document. Close that one first.':
      'ఈ పత్రానికి ఈ వాహనానికి ఇప్పటికే మరో రెన్యువల్ ఓపెన్‌లో ఉంది. ముందుగా దాన్ని ముగించండి.',
  'Renewal request not found for this vehicle.': 'ఈ వాహనానికి రెన్యువల్ అభ్యర్థన దొరకలేదు.',
  'Only C-book (RC book) photo upload is supported.': 'C-బుక్ (RC బుక్) ఫోటో మాత్రమే అప్‌లోడ్ చేయవచ్చు.',
  'Photo not found.': 'ఫోటో దొరకలేదు.',
  'Those details do not match our records. Check your date of birth and licence / vehicle number.':
      'ఈ వివరాలు మా రికార్డులతో సరిపోలలేదు. మీ పుట్టిన తేదీ మరియు లైసెన్స్ / వాహన నంబర్ సరిచూడండి.',

  // Licence
  'Enter a driving licence number.': 'డ్రైవింగ్ లైసెన్స్ నంబర్ నమోదు చేయండి.',
  'Enter a valid driving licence number.': 'సరైన డ్రైవింగ్ లైసెన్స్ నంబర్ నమోదు చేయండి.',
  'Enter your driving licence number, for example AP0920110012345.': 'మీ డ్రైవింగ్ లైసెన్స్ నంబర్ నమోదు చేయండి, ఉదా: AP0920110012345.',
  'Choose your date of birth as printed on the licence.': 'లైసెన్స్‌పై ఉన్నట్లు మీ పుట్టిన తేదీ ఎంచుకోండి.',
  'Choose your date of birth (you must be at least 16).': 'మీ పుట్టిన తేదీ ఎంచుకోండి (కనీసం 16 ఏళ్లు ఉండాలి).',
  'Choose a valid date of birth (you must be at least 16).': 'సరైన పుట్టిన తేదీ ఎంచుకోండి (కనీసం 16 ఏళ్లు ఉండాలి).',
  'Enter the date of birth, for example 26-02-1993.': 'పుట్టిన తేదీ నమోదు చేయండి, ఉదా: 26-02-1993.',
  'Enter the date of birth as day-month-year, for example 26-02-1993.': 'పుట్టిన తేదీని రోజు-నెల-సంవత్సరంగా నమోదు చేయండి, ఉదా: 26-02-1993.',
  "Enter the licence holder's date of birth, for example 26-02-1993.": 'లైసెన్స్ దారుని పుట్టిన తేదీ నమోదు చేయండి, ఉదా: 26-02-1993.',
  'No driving licence number is saved for this vehicle.': 'ఈ వాహనానికి డ్రైవింగ్ లైసెన్స్ నంబర్ సేవ్ కాలేదు.',
  'No driving licence number is saved for this vehicle record.': 'ఈ వాహన రికార్డుకు డ్రైవింగ్ లైసెన్స్ నంబర్ సేవ్ కాలేదు.',
  'No driving licence on record for this vehicle.': 'ఈ వాహనానికి డ్రైవింగ్ లైసెన్స్ నమోదు లేదు.',

  // Challans
  'Add this vehicle to your account first. You can check fines for your own vehicles.':
      'ముందుగా ఈ వాహనాన్ని మీ ఖాతాలో జోడించండి. మీ వాహనాలకు మాత్రమే జరిమానాలు చూడవచ్చు.',
  'Fine checks are not available right now. Please try again later or contact JMR.':
      'ప్రస్తుతం జరిమానాల తనిఖీ అందుబాటులో లేదు. తర్వాత ప్రయత్నించండి లేదా JMR ను సంప్రదించండి.',
  'You have checked fines many times in the last hour. Try again later.': 'గత గంటలో చాలాసార్లు జరిమానాలు చూశారు. తర్వాత ప్రయత్నించండి.',
  'PeriOne e-Challan lookup is not configured. Ask an administrator to set it up in Integrations.': 'ఇ-చలాన్ తనిఖీ ఇంకా ఏర్పాటు కాలేదు. దయచేసి JMR ను సంప్రదించండి.',
  'PeriOne e-Challan service could not be reached.': 'ఇ-చలాన్ సేవను చేరుకోలేకపోయాం.',
  'PeriOne e-Challan service returned an error.': 'ఇ-చలాన్ సేవ నుండి లోపం వచ్చింది.',
  'PeriOne returned an unreadable e-Challan response.': 'ఇ-చలాన్ సమాధానం చదవలేకపోయాం.',

  // Payments and wallet
  'Add a valid 10-digit mobile number to your profile before paying online.': 'ఆన్‌లైన్‌లో చెల్లించే ముందు మీ ప్రొఫైల్‌లో సరైన 10 అంకెల మొబైల్ నంబర్ జోడించండి.',
  'Add a valid 10-digit mobile number to your profile before using Cashfree checkout.': 'చెల్లించే ముందు మీ ప్రొఫైల్‌లో సరైన 10 అంకెల మొబైల్ నంబర్ జోడించండి.',
  'Enter a top-up amount between ₹10 and ₹50,000.': '₹10 నుండి ₹50,000 మధ్య టాప్-అప్ మొత్తం నమోదు చేయండి.',
  'Enter a valid payment reference (UTR / transaction ID).': 'సరైన చెల్లింపు రిఫరెన్స్ (UTR / లావాదేవీ ID) నమోదు చేయండి.',
  'Enter a vehicle, payment reference (UTR), and valid payment date.': 'వాహనం, చెల్లింపు రిఫరెన్స్ (UTR) మరియు సరైన చెల్లింపు తేదీ నమోదు చేయండి.',
  'Enter a real payment date.': 'సరైన చెల్లింపు తేదీ నమోదు చేయండి.',
  'Manual payment details have not been configured yet.': 'మాన్యువల్ చెల్లింపు వివరాలు ఇంకా ఏర్పాటు కాలేదు.',
  'Online payments are not available right now.': 'ప్రస్తుతం ఆన్‌లైన్ చెల్లింపులు అందుబాటులో లేవు.',
  'Online payments are not available right now. Pay by UPI or bank transfer and upload the screenshot.':
      'ప్రస్తుతం ఆన్‌లైన్ చెల్లింపులు అందుబాటులో లేవు. UPI లేదా బ్యాంక్ ట్రాన్స్‌ఫర్ ద్వారా చెల్లించి స్క్రీన్‌షాట్ అప్‌లోడ్ చేయండి.',
  'Online payments are not configured yet.': 'ఆన్‌లైన్ చెల్లింపులు ఇంకా ఏర్పాటు కాలేదు.',
  'Online payments are not configured, so the payment status cannot be checked.': 'ఆన్‌లైన్ చెల్లింపులు ఏర్పాటు కాలేదు, కాబట్టి చెల్లింపు స్థితి చూడలేం.',
  'Online payment was not found.': 'ఆన్‌లైన్ చెల్లింపు దొరకలేదు.',
  'The online payment amount is not valid.': 'ఆన్‌లైన్ చెల్లింపు మొత్తం సరైనది కాదు.',
  'The payment provider could not be reached. Try again in a minute.': 'చెల్లింపు సేవను చేరుకోలేకపోయాం. ఒక నిమిషం తర్వాత ప్రయత్నించండి.',
  'Payment not found.': 'చెల్లింపు దొరకలేదు.',
  'Payment proof not found.': 'చెల్లింపు రుజువు దొరకలేదు.',
  'Payment response does not match this order.': 'చెల్లింపు సమాధానం ఈ ఆర్డర్‌తో సరిపోలలేదు.',
  'Payment signature could not be verified.': 'చెల్లింపును ధృవీకరించలేకపోయాం.',
  'Transaction not found.': 'లావాదేవీ దొరకలేదు.',
  'Order not found.': 'ఆర్డర్ దొరకలేదు.',
  'This order is already paid.': 'ఈ ఆర్డర్‌కు ఇప్పటికే చెల్లించారు.',
  'This RC download is already paid.': 'ఈ RC డౌన్‌లోడ్‌కు ఇప్పటికే చెల్లించారు.',
  'The registration fee for this vehicle is already paid.': 'ఈ వాహనానికి రిజిస్ట్రేషన్ ఫీజు ఇప్పటికే చెల్లించారు.',
  'No fee required for this item.': 'దీనికి ఫీజు అవసరం లేదు.',
  'Unsupported wallet payment purpose.': 'ఈ చెల్లింపు వాలెట్ ద్వారా చేయలేరు.',
  'Verified payment details do not match this registration fee.': 'ధృవీకరించిన చెల్లింపు వివరాలు ఈ రిజిస్ట్రేషన్ ఫీజుతో సరిపోలలేదు.',
  'That file is not a valid PDF or image, or it is larger than 5 MB.': 'ఆ ఫైల్ సరైన PDF లేదా చిత్రం కాదు, లేదా 5 MB కంటే పెద్దది.',
  'Upload a PDF, JPG, PNG or WebP file smaller than 5 MB.': '5 MB కంటే చిన్న PDF, JPG, PNG లేదా WebP ఫైల్ అప్‌లోడ్ చేయండి.',

  // Documents
  'Choose a document to download.': 'డౌన్‌లోడ్ చేయడానికి పత్రాన్ని ఎంచుకోండి.',
  'Choose a generated RC to download.': 'డౌన్‌లోడ్ చేయడానికి RC ఎంచుకోండి.',
  'Choose a vehicle and a document to download.': 'డౌన్‌లోడ్‌కు వాహనం మరియు పత్రాన్ని ఎంచుకోండి.',
  'Document not found.': 'పత్రం దొరకలేదు.',
  'Generated RC not found.': 'RC దొరకలేదు.',
  'Generated RC record not found.': 'RC రికార్డు దొరకలేదు.',
  'Invalid notification.': 'చెల్లని నోటిఫికేషన్.',
};
