import 'package:http/browser_client.dart';
import 'package:http/http.dart' as http;

/// Web: the browser holds the HttpOnly session cookie, so requests must include credentials.
http.Client createHttpClient() => BrowserClient()..withCredentials = true;
