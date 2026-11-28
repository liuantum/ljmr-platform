import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import 'config.dart';
import 'http_client_io.dart' if (dart.library.js_interop) 'http_client_web.dart';

class ApiException implements Exception {
  ApiException(this.message, this.statusCode);
  final String message;
  final int statusCode;
  @override
  String toString() => message;
}

typedef Json = Map<String, dynamic>;

/// Talks to the LJMR API.
///
/// Web: the session lives in an HttpOnly cookie set by the server.
/// Android/iOS: the server returns a session token at sign-in; it is kept in the device keychain/keystore
/// and sent as `Authorization: Bearer <token>`.
class ApiClient {
  ApiClient._();
  static final ApiClient instance = ApiClient._();

  static const String _tokenKey = 'ljmr_session_token';
  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  final http.Client _client = createHttpClient();
  String? _token;

  /// Called when the server says the session is no longer valid.
  VoidCallback? onUnauthorized;

  String get baseUrl => AppConfig.apiBaseUrl;

  Uri uri(String path, [Map<String, String>? query]) {
    final Uri parsed = Uri.parse('$baseUrl$path');
    if (query == null || query.isEmpty) return parsed;
    return parsed.replace(queryParameters: <String, String>{...parsed.queryParameters, ...query});
  }

  Future<void> restoreToken() async {
    if (kIsWeb) return;
    try {
      _token = await _storage.read(key: _tokenKey);
    } catch (_) {
      _token = null;
    }
  }

  /// Keeps the session token. With [persist] false ("Remember me" off) it lasts until the app is closed.
  Future<void> saveToken(String? token, {bool persist = true}) async {
    if (kIsWeb) return;
    _token = token;
    try {
      if (!persist) {
        await _storage.delete(key: _tokenKey);
        return;
      }
      if (token == null || token.isEmpty) {
        await _storage.delete(key: _tokenKey);
      } else {
        await _storage.write(key: _tokenKey, value: token);
      }
    } catch (_) {
      // Storage failures only mean the user signs in again next launch.
    }
  }

  Map<String, String> _headers(bool hasBody) {
    final Map<String, String> headers = <String, String>{'Accept': 'application/json'};
    if (hasBody) headers['Content-Type'] = 'application/json';
    if (!kIsWeb) {
      headers['X-Client-Platform'] = 'mobile';
      if (_token != null && _token!.isNotEmpty) headers['Authorization'] = 'Bearer $_token';
    }
    return headers;
  }

  Future<dynamic> _send(String method, String path, {Object? body, Map<String, String>? query, bool notifyUnauthorized = true}) async {
    final Uri target = uri(path, query);
    final String encoded = jsonEncode(body ?? <String, dynamic>{});
    http.Response response;
    try {
      final Future<http.Response> request;
      switch (method) {
        case 'POST':
          request = _client.post(target, headers: _headers(true), body: encoded);
          break;
        case 'PATCH':
          request = _client.patch(target, headers: _headers(true), body: encoded);
          break;
        case 'DELETE':
          request = _client.delete(target, headers: _headers(false));
          break;
        default:
          request = _client.get(target, headers: _headers(false));
      }
      response = await request.timeout(const Duration(seconds: 30));
    } catch (_) {
      throw ApiException('Could not reach the JMR server. Check your connection and try again.', 0);
    }
    dynamic data;
    try {
      if (response.body.isNotEmpty) {
        data = jsonDecode(response.body);
      }
    } catch (_) {
      try {
        data = response.bodyBytes.isEmpty ? null : jsonDecode(utf8.decode(response.bodyBytes));
      } catch (_) {
        data = null;
      }
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      String message = 'Something went wrong. Try again.';
      if (data is Map && data['error'] is String) {
        message = data['error'] as String;
      } else if (response.body.isNotEmpty && response.body.length < 200 && !response.body.trim().startsWith('<')) {
        message = response.body.trim();
      }
      if (response.statusCode == 401 && notifyUnauthorized) onUnauthorized?.call();
      throw ApiException(message, response.statusCode);
    }
    return data;
  }

  Future<dynamic> get(String path, {Map<String, String>? query, bool notifyUnauthorized = true}) =>
      _send('GET', path, query: query, notifyUnauthorized: notifyUnauthorized);
  Future<dynamic> post(String path, [Object? body]) => _send('POST', path, body: body);
  Future<dynamic> patch(String path, [Object? body]) => _send('PATCH', path, body: body);
  Future<dynamic> delete(String path, [Object? body]) => _send('DELETE', path, body: body);

  /// Downloads binary content (images) with the session attached.
  Future<Uint8List> getBytes(String path) async {
    http.Response response;
    try {
      response = await _client.get(uri(path), headers: _headers(false)).timeout(const Duration(seconds: 30));
    } catch (_) {
      throw ApiException('Could not reach the JMR server.', 0);
    }
    if (response.statusCode != 200) throw ApiException('Could not load the file.', response.statusCode);
    return response.bodyBytes;
  }

  Future<Json> getMap(String path, {Map<String, String>? query}) async {
    final dynamic data = await get(path, query: query);
    return data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
  }

  /// For endpoints that answer `{items: [...]}`.
  Future<List<Json>> items(String path, {Map<String, String>? query}) async {
    final dynamic data = await get(path, query: query);
    if (data is Map && data['items'] is List) return asMaps(data['items']);
    return <Json>[];
  }
}

List<Json> asMaps(dynamic value) {
  if (value is! List) return <Json>[];
  return value.whereType<Map>().map((Map e) => Map<String, dynamic>.from(e)).toList();
}

Json asMap(dynamic value) => value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};
