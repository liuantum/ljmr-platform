import 'package:flutter/foundation.dart';

/// Build-time settings, passed with `--dart-define=NAME=value`.
class AppConfig {
  /// Address of the LJMR API, for example https://api.ljmr.in.
  /// Web release builds default to the page's own origin (the web container proxies /api to the backend).
  static const String _apiBase = String.fromEnvironment('API_BASE_URL');

  static String get apiBaseUrl {
    if (_apiBase.isNotEmpty) return _apiBase.replaceAll(RegExp(r'/+$'), '');
    if (kIsWeb) return kReleaseMode ? Uri.base.origin : 'http://localhost:4000';
    if (kReleaseMode) return 'https://ljmr-platform.vercel.app';
    // Android emulator reaches the host computer at 10.0.2.2; the iOS simulator uses localhost.
    if (defaultTargetPlatform == TargetPlatform.android) return 'http://10.0.2.2:4000';
    return 'http://localhost:4000';
  }

  /// The Android and iOS apps are for customers only. Admin and staff use the web portal.
  static bool get isMobileApp => !kIsWeb;
}
