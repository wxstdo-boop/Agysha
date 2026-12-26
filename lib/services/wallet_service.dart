import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum WalletTransactionKind { topUp, send, withdraw, receive }

class WalletTransaction {
  const WalletTransaction({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.amountCents,
    required this.kind,
    required this.createdAt,
  });

  final String id;
  final String title;
  final String subtitle;
  final int amountCents;
  final WalletTransactionKind kind;
  final DateTime createdAt;

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'subtitle': subtitle,
    'amountCents': amountCents,
    'kind': kind.name,
    'createdAt': createdAt.toIso8601String(),
  };

  static WalletTransaction? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final kindName = raw['kind'];
    final kind = WalletTransactionKind.values
        .where((value) => value.name == kindName)
        .firstOrNull;
    final createdAt = DateTime.tryParse(raw['createdAt']?.toString() ?? '');
    if (kind == null || createdAt == null) return null;
    return WalletTransaction(
      id: raw['id']?.toString() ?? '',
      title: raw['title']?.toString() ?? '',
      subtitle: raw['subtitle']?.toString() ?? '',
      amountCents: (raw['amountCents'] as num?)?.toInt() ?? 0,
      kind: kind,
      createdAt: createdAt,
    );
  }
}

class WalletService extends ChangeNotifier {
  WalletService._();

  static final WalletService instance = WalletService._();

  static const _balanceKey = 'agysha_wallet_balance_cents';
  static const _transactionsKey = 'agysha_wallet_transactions';

  bool _loaded = false;
  int _balanceCents = 0;
  final List<WalletTransaction> _transactions = [];

  bool get loaded => _loaded;
  int get balanceCents => _balanceCents;
  List<WalletTransaction> get transactions =>
      List<WalletTransaction>.unmodifiable(_transactions);

  Future<void> load() async {
    if (_loaded) return;
    final prefs = await SharedPreferences.getInstance();
    _balanceCents = prefs.getInt(_balanceKey) ?? 0;
    final raw = prefs.getString(_transactionsKey);
    if (raw != null) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final item in decoded) {
            final transaction = WalletTransaction.fromJson(item);
            if (transaction != null) _transactions.add(transaction);
          }
        }
      } catch (_) {
        _transactions.clear();
      }
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> resetForTesting() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_balanceKey);
    await prefs.remove(_transactionsKey);
    _loaded = false;
    _balanceCents = 0;
    _transactions.clear();
    notifyListeners();
  }

  Future<bool> topUp(int amountCents) async {
    if (amountCents <= 0) return false;
    await load();
    _balanceCents += amountCents;
    await _addTransaction(WalletTransaction(
      id: '${DateTime.now().microsecondsSinceEpoch}-topup',
      title: 'Пополнение',
      subtitle: 'Демо-баланс',
      amountCents: amountCents,
      kind: WalletTransactionKind.topUp,
      createdAt: DateTime.now(),
    ));
    return true;
  }

  Future<bool> sendP2P({
    required int amountCents,
    required String recipient,
  }) async {
    if (amountCents <= 0 || recipient.trim().isEmpty) return false;
    await load();
    if (_balanceCents < amountCents) return false;
    _balanceCents -= amountCents;
    await _addTransaction(WalletTransaction(
      id: '${DateTime.now().microsecondsSinceEpoch}-send',
      title: 'P2P-перевод',
      subtitle: recipient.trim(),
      amountCents: -amountCents,
      kind: WalletTransactionKind.send,
      createdAt: DateTime.now(),
    ));
    return true;
  }

  Future<bool> withdraw({
    required int amountCents,
    required String destination,
  }) async {
    if (amountCents <= 0 || destination.trim().isEmpty) return false;
    await load();
    if (_balanceCents < amountCents) return false;
    _balanceCents -= amountCents;
    await _addTransaction(WalletTransaction(
      id: '${DateTime.now().microsecondsSinceEpoch}-withdraw',
      title: 'Вывод',
      subtitle: destination.trim(),
      amountCents: -amountCents,
      kind: WalletTransactionKind.withdraw,
      createdAt: DateTime.now(),
    ));
    return true;
  }

  Future<bool> receiveP2P({
    required int amountCents,
    required String sender,
  }) async {
    if (amountCents <= 0 || sender.trim().isEmpty) return false;
    await load();
    _balanceCents += amountCents;
    await _addTransaction(WalletTransaction(
      id: '${DateTime.now().microsecondsSinceEpoch}-receive',
      title: 'P2P-поступление',
      subtitle: sender.trim(),
      amountCents: amountCents,
      kind: WalletTransactionKind.receive,
      createdAt: DateTime.now(),
    ));
    return true;
  }

  Future<void> _addTransaction(WalletTransaction transaction) async {
    _transactions.insert(0, transaction);
    if (_transactions.length > 200) _transactions.removeLast();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_balanceKey, _balanceCents);
    await prefs.setString(
      _transactionsKey,
      jsonEncode(_transactions.map((item) => item.toJson()).toList()),
    );
    notifyListeners();
  }
}
