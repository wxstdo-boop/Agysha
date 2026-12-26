import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class WalletApiService {
  WalletApiService._();

  static final WalletApiService instance = WalletApiService._();

  static const _baseUrlFromBuild =
      String.fromEnvironment('AGYSHA_WALLET_API_URL');
  static const _userKey = 'agysha_wallet_server_user';
  static const _tokenKey = 'agysha_wallet_server_token';

  bool get configured => _baseUrlFromBuild.trim().isNotEmpty;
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
    return future;
  }

  Future<Map<String, Object?>> _ensureRegistrationInner() async {
    final prefs = await SharedPreferences.getInstance();
    final savedUser = prefs.getString(_userKey);
    final savedToken = prefs.getString(_tokenKey);
    if (savedUser != null &&
        savedUser.isNotEmpty &&
        savedToken != null &&
        savedToken.isNotEmpty) {
      return {'userId': savedUser, 'token': savedToken};
    }
    final response = await http.post(
      Uri.parse('$baseUrl/api/v1/wallet/register'),
      headers: const {'Content-Type': 'application/json'},
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('wallet_register_failed');
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final userId = data['userId']?.toString();
    final token = data['token']?.toString();
    if (userId == null || token == null) {
      throw Exception('wallet_register_invalid');
    }
    await prefs.setString(_userKey, userId);
    await prefs.setString(_tokenKey, token);
    return {'userId': userId, 'token': token};
  }

  Future<Map<String, Object?>> getWallet() async {
    if (!configured) throw Exception('wallet_api_not_configured');
    final registration = await _ensureRegistration();
    final response = await http.get(
      Uri.parse('$baseUrl/api/v1/wallet'),
      headers: _headers(registration),
    );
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
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        'payout_failed:${response.statusCode}:${response.body}',
      );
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
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('topup_failed:${response.statusCode}:${response.body}');
      }
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final url = data['paymentUrl']?.toString();
      if (url == null || url.isEmpty) {
        throw Exception('topup_url_missing');
      }
      return Uri.parse(url);
    }
  }

  Map<String, String> _headers(Map<String, Object?> registration) =>
      <String, String>{
        'Content-Type': 'application/json',
        'X-Wallet-User': registration['userId']?.toString() ?? '',
        'X-Wallet-Token': registration['token']?.toString() ?? '',
      };
}
