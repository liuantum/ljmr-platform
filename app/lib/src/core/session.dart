import 'package:flutter/foundation.dart';

import 'api.dart';
import 'downloads.dart' show clearDocumentTemplateCache;
import 'reminders.dart';

class TwoFactorChallenge {
  const TwoFactorChallenge({required this.tempToken, required this.phoneMasked, required this.channel, required this.message});
  final String tempToken;
  final String phoneMasked;
  final String channel;
  final String message;
}

class Account {
  const Account({required this.id, required this.fullName, required this.email, required this.role});
  final String id;
  final String fullName;
  final String email;
  final String role;

  bool get isAdmin => role == 'admin';
  bool get isStaff => role == 'staff';
  bool get isCustomer => role == 'customer';
  String get firstName => fullName.trim().split(RegExp(r'\s+')).first;

  static Account fromJson(Map<dynamic, dynamic> json) =>
      Account(id: '${json['id']}', fullName: '${json['full_name'] ?? ''}', email: '${json['email'] ?? ''}', role: '${json['role'] ?? 'customer'}');
}

/// The signed-in account. Widgets listen to it to switch between the public site and the portals.
class AppSession extends ChangeNotifier {
  AppSession._() {
    _api.onUnauthorized = () {
      if (account != null) expire();
    };
  }
  static final AppSession instance = AppSession._();

  final ApiClient _api = ApiClient.instance;
  Account? account;
  bool ready = false;

  Future<void> restore() async {
    await _api.restoreToken();
    try {
      final dynamic data = await _api.get('/api/auth/me', notifyUnauthorized: false);
      account = data is Map && data['account'] is Map ? Account.fromJson(data['account'] as Map) : null;
    } on ApiException catch (error) {
      if (error.statusCode == 401) await _api.saveToken(null);
      account = null;
    }
    ready = true;
    notifyListeners();
  }

  void _accept(dynamic data) {
    clearDocumentTemplateCache();
    final Map<dynamic, dynamic> map = data as Map;
    account = Account.fromJson(map['account'] as Map);
  }

  /// [identifier] is an email address or a mobile number.
  /// Returns [TwoFactorChallenge] if 2FA verification is required before sign-in completes.
  Future<TwoFactorChallenge?> login(String identifier, String password, {bool remember = true}) async {
    final dynamic data = await _api.post('/api/auth/login', <String, dynamic>{'identifier': identifier, 'password': password});
    if (data is Map && data['requires_2fa'] == true) {
      return TwoFactorChallenge(
        tempToken: '${data['temp_token']}',
        phoneMasked: '${data['phone_masked'] ?? ''}',
        channel: '${data['channel'] ?? 'whatsapp'}',
        message: '${data['message'] ?? 'Enter the 6-digit verification code.'}',
      );
    }
    if (data is Map && data['token'] is String) await _api.saveToken(data['token'] as String, persist: remember);
    _accept(data);
    notifyListeners();
    return null;
  }

  Future<void> verify2fa(String tempToken, String code, {bool remember = true}) async {
    final dynamic data = await _api.post('/api/auth/2fa/verify', <String, dynamic>{'temp_token': tempToken, 'code': code});
    if (data is Map && data['token'] is String) await _api.saveToken(data['token'] as String, persist: remember);
    _accept(data);
    notifyListeners();
  }

  Future<void> loginWithOtp(String phone, String code, {bool remember = true}) async {
    final dynamic data = await _api.post('/api/auth/otp/verify', <String, dynamic>{'phone': phone, 'code': code, 'purpose': 'login'});
    if (data is Map && data['token'] is String) await _api.saveToken(data['token'] as String, persist: remember);
    _accept(data);
    notifyListeners();
  }

  Future<void> register(Map<String, dynamic> payload) async {
    final dynamic data = await _api.post('/api/auth/register', payload);
    if (data is Map && data['token'] is String) await _api.saveToken(data['token'] as String);
    _accept(data);
    notifyListeners();
  }

  Future<void> logout() async {
    try {
      await _api.post('/api/auth/logout');
    } on ApiException {
      // The local session is cleared either way.
    }
    await expire();
  }

  /// Clears the local session after the server ended it (expiry, password change, blocked account).
  Future<void> expire() async {
    clearDocumentTemplateCache();
    await LocalReminders.instance.clear();
    await _api.saveToken(null);
    account = null;
    notifyListeners();
  }
}
