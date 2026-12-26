import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class WalletApiService {
  WalletApiService._();

  static final WalletApiService instance = WalletApiService._();

  static const _baseUrlFromBuild =
      String.fromEnvironment('AGYSHA_WALLET_API_URL');
  static const _userKey = 'agysha_wallet_server_user';
  static const _tokenKey = 'agysha_wallet_server_token';
  static const _secureStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(
      resetOnError: false,
      migrateOnAlgorithmChange: true,
      migrateWithBackup: true,
    ),
  );

  bool get configured {
    final uri = Uri.tryParse(baseUrl);
    return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty &&
        uri.userInfo.isEmpty && !uri.hasQuery && !uri.hasFragment;
  }

  // Accept only payment codes issued on the national QR host.
  static Uri checkedPaymentUrl(String value, int amountCents) {
    final uri = Uri.tryParse(value);
    if (!RegExp(r'^https://qr\.nspk\.ru/[A-Za-z0-9_-]+(?:\?[^\s#]*)?$').hasMatch(value) ||
        uri == null || uri.host != 'qr.nspk.ru' ||
        (uri.queryParametersAll['sum']?.join(',') ?? '$amountCents') != '$amountCents' ||
        (uri.queryParametersAll['cur']?.join(',') ?? 'RUB') != 'RUB') {
      throw const FormatException('invalid_sbp_payment_url');
    }
    return uri;
  }
  String get baseUrl => _baseUrlFromBuild.trim().replaceFirst(
        RegExp(r'/$'),
        '',
      );

  Future<Map<String, Object?>>? _registration;

  Future<Map<String, Object?>> _ensureRegistration() async {
    final existing = _registration;
    if (existing != null) return existing;
    final future = _ensureRegistrationInner();
    _registration = future;
    try {
      return await future;
    } catch (_) {
      if (identical(_registration, future)) _registration = null;
      rethrow;
    }
  }

  Future<Map<String, Object?>> _ensureRegistrationInner() async {
    final prefs = await SharedPreferences.getInstance();
    final secureUser = await _secureStorage.read(key: _userKey);
    final secureToken = await _secureStorage.read(key: _tokenKey);
    if (secureUser != null &&
        secureUser.isNotEmpty &&
        secureToken != null &&
        secureToken.isNotEmpty) {
      await _removeLegacyCredentials(prefs);
      return {'userId': secureUser, 'token': secureToken};
    }

    final savedUser = prefs.getString(_userKey);
    final savedToken = prefs.getString(_tokenKey);
    if (savedUser != null &&
        savedUser.isNotEmpty &&
        savedToken != null &&
        savedToken.isNotEmpty) {
      await _secureStorage.write(key: _userKey, value: savedUser);
      await _secureStorage.write(key: _tokenKey, value: savedToken);
      await _removeLegacyCredentials(prefs);
      return {'userId': savedUser, 'token': savedToken};
    }
    final response = await http.post(
      Uri.parse('$baseUrl/api/v1/wallet/register'),
      headers: const {'Content-Type': 'application/json'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('wallet_register_failed');
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final userId = data['userId']?.toString();
    final token = data['token']?.toString();
    if (userId == null || token == null) {
      throw Exception('wallet_register_invalid');
    }
    await _secureStorage.write(key: _userKey, value: userId);
    await _secureStorage.write(key: _tokenKey, value: token);
    return {'userId': userId, 'token': token};
  }

  Future<void> _removeLegacyCredentials(SharedPreferences prefs) async {
    for (final key in [_userKey, _tokenKey]) {
      if (prefs.containsKey(key) && !await prefs.remove(key)) {
        throw Exception('wallet_legacy_credentials_removal_failed');
      }
    }
  }

  Future<Map<String, Object?>> getWallet() async {
    if (!configured) throw Exception('wallet_api_not_configured');
    final registration = await _ensureRegistration();
    final response = await http.get(
      Uri.parse('$baseUrl/api/v1/wallet'),
      headers: _headers(registration),
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('wallet_load_failed');
    }
    return jsonDecode(response.body) as Map<String, Object?>;
  }

  Future<void> payout({
    required int amountCents,
    required String destination,
  }) async {
    if (!configured) throw Exception('wallet_api_not_configured');
    final registration = await _ensureRegistration();
    final idempotency = '${registration['userId']}'
        '-${DateTime.now().microsecondsSinceEpoch}';
    final response = await http.post(
      Uri.parse('$baseUrl/api/v1/wallet/payout'),
      headers: _headers(registration),
      body: jsonEncode({
        'amountCents': amountCents,
        'destination': destination,
        'idempotencyKey': idempotency,
      }),
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        'payout_failed:${response.statusCode}:${response.body}',
      );
    }
  }

  Future<Uri> topUp({
    required int amountCents,
  }) async {
    if (!configured) throw Exception('wallet_api_not_configured');
    final registration = await _ensureRegistration();
    final response = await http.post(
      Uri.parse('$baseUrl/api/v1/wallet/topup'),
      headers: _headers(registration),
      body: jsonEncode({
        'amountCents': amountCents,
        'idempotencyKey':
            '${registration['userId']}-${DateTime.now().microsecondsSinceEpoch}',
      }),
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('topup_failed:${response.statusCode}:${response.body}');
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final url = data['paymentUrl']?.toString();
    if (url == null || url.isEmpty) {
      throw Exception('topup_url_missing');
    }
    return checkedPaymentUrl(url, amountCents);
  }

  Map<String, String> _headers(Map<String, Object?> registration) =>
      <String, String>{
        'Content-Type': 'application/json',
        'X-Wallet-User': registration['userId']?.toString() ?? '',
        'X-Wallet-Token': registration['token']?.toString() ?? '',
      };
}
