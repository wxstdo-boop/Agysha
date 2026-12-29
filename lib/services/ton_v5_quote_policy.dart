import 'dart:convert';

import 'package:ton_dart/ton_dart.dart';

import 'ton_v5_capabilities.dart';

/// Review-only checks for the plain USDT gasless transfer protocol.
/// The trusted inputs come from the selected local account and the user's
/// approval, not from the untrusted estimate response. This does not sign,
/// broadcast, or constitute permission to spend.
class GaslessUsdtReview {
  const GaslessUsdtReview._(
    this.fee,
    this.validUntil,
    this.owner,
    this.jetton,
    this.relay,
    this.actions,
    this.principalHash,
  );
  final TonAddress owner, jetton;
  final String relay;
  final String principalHash;
  final List<OutActionSendMsg> actions;
  final BigInt fee;
  final int validUntil;

  static String _raw(Object? value) {
    if (value is! String || !RegExp(r'^0:[0-9a-fA-F]{64}$').hasMatch(value)) {
      throw const FormatException('Invalid address in gasless estimate');
    }
    return value.toLowerCase();
  }

  static BigInt _units(Object? value) {
    if (value is! String || !RegExp(r'^\d{1,20}$').hasMatch(value)) {
      throw const FormatException('Invalid amount in gasless estimate');
    }
    return BigInt.parse(value);
  }

  static Cell _cell(Object? value) {
    if (value is! String || value.length > 32768 ||
        !RegExp(r'^[0-9a-fA-F]+$').hasMatch(value) || value.length.isOdd) {
      throw const FormatException('Invalid gasless message payload');
    }
    return Cell.fromHex(value);
  }

  /// Require two transfers only, both to the independently verified USDT
  /// jetton account. The principal message must match the one emulated by
  /// the signer; the fee message must be a plain transfer to the agreed relay.
  static GaslessUsdtReview validate({
    required Object? estimate,
    required TonGaslessCapabilities config,
    required TonAddress owner,
    required TonAddress verifiedUsdtWallet,
    required Cell approvedPrincipal,
    required BigInt approvedPrincipalNanoTon,
    required BigInt maximumFeeUsdt,
    required BigInt maximumFeeMessageNanoTon,
    required int now,
  }) {
    if (!config.supportsUsdt || estimate is! Map ||
        estimate['protocol_name'] != 'gasless' ||
        _raw(estimate['from']) != owner.toRawAddress().toLowerCase() ||
        _raw(estimate['relay_address']) != config.relayAddress) {
      throw const FormatException('Gasless quote identity mismatch');
    }
    final expiry = estimate['valid_until'];
    if (expiry is! int || expiry <= now + 15 || expiry > now + 300) {
      throw const FormatException('Gasless quote expired');
    }
    final fee = _units(estimate['commission']);
    if (fee <= BigInt.zero || fee > maximumFeeUsdt) {
      throw const FormatException('Gasless fee outside approved range');
    }
    final messages = estimate['messages'];
    if (messages is! List || messages.length != 2) {
      throw const FormatException('Unexpected gasless actions');
    }
    final actions = <OutActionSendMsg>[];
    var principal = false;
    var payment = false;
    for (final message in messages) {
      if (message is! Map || message['stateInit'] != null ||
          message['state_init'] != null ||
          _raw(message['address']) != verifiedUsdtWallet.toRawAddress().toLowerCase()) {
        throw const FormatException('Unexpected gasless message target or init');
      }
      final value = _units(message['amount']);
      final cell = _cell(message['payload']);
      final action = OutActionSendMsg(
        mode: SendModeConst.payGasSeparately | SendModeConst.ignoreErrors,
        outMessage: TonHelper.internal(destination: verifiedUsdtWallet, amount: value, bounce: true, body: cell),
      );
      if (cell.toHex() == approvedPrincipal.toHex()) {
        // A relayer may optimize attached TON below the requested budget.
        // Never allow a zero value or any increase, and keep the exact USDT body.
        if (principal || value <= BigInt.zero || value > approvedPrincipalNanoTon) {
          throw const FormatException('Unexpected principal transfer');
        }
        principal = true;
        actions.add(action);
        continue;
      }
      if (payment || value <= BigInt.zero || value > maximumFeeMessageNanoTon) {
        throw const FormatException('Unexpected gasless reimbursement');
      }
      final slice = cell.beginParse();
      if (slice.loadUint32() != 0x0f8a7ea5) {
        throw const FormatException('Unexpected fee opcode');
      }
      slice.loadUint64(); // query id does not authorize an additional transfer.
      if (slice.loadCoins() != fee ||
          slice.loadAddress().toRawAddress().toLowerCase() != config.relayAddress) {
        throw const FormatException('Unexpected fee amount or recipient');
      }
      final refund = slice.loadAddress().toRawAddress().toLowerCase();
      if (refund != owner.toRawAddress().toLowerCase() && refund != config.relayAddress) {
        throw const FormatException('Unexpected reimbursement refund destination');
      }
      // Reject custom payloads, forwarded calls and any trailing data. A relay
      // that needs different semantics must receive a separate reviewed flow.
      if (slice.loadBoolean() || slice.loadCoins() != BigInt.zero ||
          slice.loadBoolean() || slice.remainingBits != 0 || slice.remainingRefs != 0) {
        throw const FormatException('Unexpected extra reimbursement payload');
      }
      payment = true;
      actions.add(action);
    }
    if (!principal || !payment) {
      throw const FormatException('Incomplete gasless quote');
    }
    return GaslessUsdtReview._(
      fee,
      expiry,
      owner,
      verifiedUsdtWallet,
      config.relayAddress,
      List.unmodifiable(actions),
      base64Encode(approvedPrincipal.hash()),
    );
  }
}
