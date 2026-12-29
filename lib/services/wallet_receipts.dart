import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'notification_service.dart';
import 'prefs.dart';
import 'ton_service.dart';
import 'ton_wallet.dart';

/// First sync establishes a baseline. A pending action must stay eligible
/// when the indexer later marks it finalized, even with the same timestamp.
Future<void> processReceipts(
  String owner,
  List<WalletActivity> rows,
  Future<void> Function(int id, String amount) notify,
) async {
  final key = 'ton_seen_${sha256.convert(utf8.encode(owner))}';
  final saved = globalPrefs.getStringList(key);
  final seen = saved?.toSet() ?? <String>{};
  final fresh = <String>{};
  for (final row in rows.reversed) {
    if (!row.incoming ||
        !row.finalised ||
        !row.success ||
        row.id.isEmpty ||
        (row.asset != 'USDT' && row.asset != 'TON')) {
      continue;
    }
    final hash = sha256.convert(utf8.encode(row.id)).toString();
    if (!fresh.add(hash) || saved == null || seen.contains(hash)) continue;
    final id = 0x40000000 | int.parse(hash.substring(0, 7), radix: 16);
    await notify(id, '+${row.amount} ${row.asset}');
  }
  if (saved == null || !seen.containsAll(fresh)) {
    await globalPrefs.setStringList(
      key,
      {...fresh.toList().reversed, ...seen}.take(150).toList(),
    );
  }
}

Future<void> syncReceipts(String owner, List<WalletActivity> rows) async {
  if (!(globalPrefs.getBool('notifications_enabled') ?? true)) return;
  await processReceipts(owner, rows, (id, amount) async {
    final service = NotificationService();
    await service.init();
    await service.showWalletReceipt(id, amount);
  });
}

Future<void> backgroundReceipts() async {
  if (!(globalPrefs.getBool('notifications_enabled') ?? true)) return;
  final vault = WalletVault();
  final owner = await vault.receiptOwner();
  if (owner == null) return;
  final api = TonCenter();
  try {
    final rows = await api.activity(owner);
    if (await vault.receiptOwner() == owner) await syncReceipts(owner, rows);
  } finally {
    api.close();
  }
}
