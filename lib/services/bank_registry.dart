import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:html/parser.dart' as html;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/bank_directory_data.dart';

class BankRegistry {
  const BankRegistry(this.names, this.date, {this.identityCodes = const {}});
  final List<String> names;
  final String date;
  final Map<String, String> identityCodes;

  static final bundled = BankRegistry(
    licensedBankNames,
    bankDirectoryAsOf,
    identityCodes: Map<String, String>.unmodifiable({
      for (final entry in bankCreditRatings.entries)
        entry.key: entry.value.identity,
    }),
  );

  BankCreditRating? creditRatingFor(String name) {
    final identity = identityCodes[name];
    if (identity == null) return null;
    return bankCreditRatings.values.where((r) => r.identity == identity).firstOrNull;
  }

  static const _cacheKey = 'cbr.bank.registry.v1';

  static int _dateKey(String date) {
    final parts = date.split(',').first.split('.');
    return int.tryParse(parts.reversed.join()) ?? 0;
  }

  static BankRegistry parse(Uint8List bytes) {
    final document = html.parse(utf8.decode(bytes));
    final date = RegExp(
      r'по состоянию на (\d{2}\.\d{2}\.\d{4}) \((\d\d:\d\d МСК)\)',
    ).firstMatch(document.querySelector('title')?.text ?? '');
    if (date == null) throw const FormatException('Unknown registry date');
    final names = <String>{};
    final identities = <String, String>{};
    final seenOgrn = <String>{};
    for (final row in document.querySelectorAll('tr')) {
      final cells = row.children;
      if (cells.length < 9 ||
          cells[1].text.trim().isNotEmpty ||
          cells[7].text.trim() != 'Действующая') {
        continue;
      }
      final link = cells[4].querySelector('a');
      final name = link?.text.trim() ?? '';
      if (link?.attributes['href'] !=
              '/finorg/foinfo/?ogrn=${cells[3].text.trim()}' ||
          name.isEmpty ||
          name.length > 250) {
        throw const FormatException('Unexpected bank record');
      }
      final registration = cells[2].text.trim();
      final ogrn = cells[3].text.trim();
      if (RegExp(r'^\d{13}$').hasMatch(ogrn) && !seenOgrn.add(ogrn)) continue;
      names.add(name);
      if (RegExp(r'^\d{1,4}$').hasMatch(registration) &&
          RegExp(r'^\d{13}$').hasMatch(ogrn)) {
        identities[name] = '$registration:$ogrn';
      }
    }
    if (names.length < 200) throw const FormatException('Incomplete register');
    return BankRegistry(
      names.toList(),
      '${date[1]}, ${date[2]}',
      identityCodes: Map<String, String>.unmodifiable(identities),
    );
  }

  // Load the last usable copy immediately and check the CBR once per day.
  static Stream<BankRegistry> updates({bool force = false}) async* {
    var current = bundled;
    try {
      final prefs = await SharedPreferences.getInstance();
      final cached = prefs.getString(_cacheKey);
      if (cached != null) {
        try {
          final data = jsonDecode(cached) as Map;
          final saved = BankRegistry(
            List<String>.from(data['names'] as List),
            data['date'] as String,
            identityCodes: data['identityCodes'] is Map
                ? Map<String, String>.from(data['identityCodes'] as Map)
                : const {},
          );
          if (_dateKey(saved.date) >= _dateKey(current.date) &&
              saved.names.length >= 200 && saved.identityCodes.isNotEmpty) {
            current = saved;
            if (!force) yield saved;
            final age = DateTime.now().difference(
              DateTime.parse(data['checked'] as String),
            );
            if (!force &&
                !age.isNegative &&
                age.inHours < 24 &&
                saved.identityCodes.isNotEmpty) {
              return;
            }
          }
        } catch (_) {
          // A damaged cache must not prevent a fresh download.
        }
      }
      final response = await http
          .get(Uri.parse(bankDirectorySource))
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200 || response.bodyBytes.length > 4000000) {
        return;
      }
      final fresh = await compute(parse, response.bodyBytes);
      if (_dateKey(fresh.date) < _dateKey(current.date) ||
          fresh.names.length < current.names.length * .9) {
        return;
      }
      if (fresh.identityCodes.isEmpty) return;
      yield fresh;
      await prefs.setString(
        _cacheKey,
        jsonEncode({
          'names': fresh.names,
          'date': fresh.date,
          'identityCodes': fresh.identityCodes,
          'checked': DateTime.now().toIso8601String(),
        }),
      );
    } catch (_) {
      // The offline directory stays available without a network or preferences.
    }
  }
}
