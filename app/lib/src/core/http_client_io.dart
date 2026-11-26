import 'package:http/http.dart' as http;

/// Android and iOS: plain client. ApiClient adds the Bearer token itself.
http.Client createHttpClient() => http.Client();
