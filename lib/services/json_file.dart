import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart' show DartAesGcm;
import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

import 'prefs.dart';

class JsonFileException implements Exception {
  const JsonFileException(this.message, [this.cause]);

  final String message;
  final Object? cause;

  @override
  String toString() => cause == null ? message : '$message: $cause';
}

class JsonFileConflictException extends JsonFileException {
  const JsonFileConflictException(super.message);
}

class JsonFile {
  static const _format = 'agysha-json-v1';
  static const _keyName = 'agysha_database_key_v1';
  // Формат и ключ прежнего бренда (Keramika). Их ОБЯЗАТЕЛЬНО читать: у
  // обновившихся пользователей файлы и ключ уже записаны под этими именами.
  // Без обратной совместимости приложение увидело бы «пустое» хранилище,
  // сгенерировало новый ключ и потеряло привычки, задачи и будильники.
  static const _legacyFormat = 'keramika-json-v1';
  static const _legacyKeyName = 'keramika_database_key_v1';
  static const _recoveryModeKey = 'json_storage_recovery_v1';
  static const _recoveryCompleteKey = 'json_storage_recovery_complete_v1';
  static const _recoveryGenerationKey = 'json_storage_recovery_generation_v1';
  // AES-GCM чистым Dart. Системный шифр (`cryptography_flutter`) не
  // подключаем: плагин тянет плагин `kotlin-android`, а с AGP 9 сборка
  // падает. Повторной работы он всё равно больше не делает — расшифровка
  // кешируется (`_plainCache`), а пишутся только изменившиеся документы.
  static final _cipher = DartAesGcm.with256bits();
  static final _random = Random.secure();
  // Never let the plugin erase the secure-storage entry automatically after
  // a Keystore error. Losing this key would make the encrypted JSON files
  // unreadable, so keep the original state and fail closed for recovery.
  static const _secureStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(
      resetOnError: false,
      migrateOnAlgorithmChange: true,
      migrateWithBackup: true,
    ),
  );
  static FlutterSecureStorage _recoverySecureStorage = _recoveryStorageFor(
    'v1',
  );
  static FlutterSecureStorage _activeSecureStorage = _secureStorage;
  static final Map<String, String?> _observed = {};
  // Расшифрованный текст, уже разобранный из конкретного содержимого файла:
  // ключ → (что лежало на диске, что было внутри). Автосохранение каждые
  // 10 секунд перечитывает ВСЕ файлы, чтобы сравнить их с памятью, и без
  // этого кеша каждый такой проход заново расшифровывал их все на UI-изоляте.
  static final Map<String, (String, String)> _plainCache = {};
  // Ключ, которым этот кеш заполнен. Ключ подменяется при восстановлении
  // из бэкапа и в тестах — тогда старый кеш обязан исчезнуть, иначе
  // расшифровка «чужим» ключом прошла бы из памяти и не заметила ошибку.
  static SecretKey? _plainCacheKey;
  static final Map<String, Future<void>> _queues = {};
  static final Map<String, Future<String?>> _queuedReads = {};
  static Directory? _dir;
  static Future<SecretKey>? _keyFuture;

  static Future<Directory> get _directory async {
    _dir ??= await getApplicationDocumentsDirectory();
    return _dir!;
  }

  static Future<void> initialize() async {
    if (globalPrefs.getBool(_recoveryModeKey) == true) {
      await _useRecoveryStore();
      if (globalPrefs.getBool(_recoveryCompleteKey) != true) {
        throw const JsonFileException(
          'A backup must be restored to finish storage recovery',
        );
      }
    } else {
      _activeSecureStorage = _secureStorage;
      _dir = null;
    }
    await _encryptionKey();
  }

  static bool canRecoverFromBackup(Object error) {
    final message = error.toString().toLowerCase();
    return error is JsonFileException ||
        message.contains('migration failed after algorithm change') ||
        message.contains('failed to unwrap key') ||
        message.contains('key type incompatible with cipher');
  }

  /// Switches to a separate encrypted store while leaving the unreadable
  /// original files and secure-storage entries untouched for recovery.
  static Future<void> beginBackupRecovery() async {
    if (!await globalPrefs.setBool(_recoveryModeKey, true)) {
      throw const JsonFileException('Could not start backup recovery');
    }
    await globalPrefs.remove(_recoveryCompleteKey);
    // Give each recovery attempt a fresh Keystore namespace and document
    // directory. If Android has orphaned the previous key, importing into
    // that same namespace would reproduce the startup failure on next launch.
    final generation = List<int>.generate(
      12,
      (_) => _random.nextInt(256),
    ).map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
    if (!await globalPrefs.setString(_recoveryGenerationKey, generation)) {
      throw const JsonFileException('Could not prepare a fresh recovery store');
    }
    await _useRecoveryStore();
    _keyFuture = null;
    _observed.clear();
    await (await _directory).create(recursive: true);
    await _encryptionKey();
  }

  static Future<void> completeBackupRecovery() async {
    if (!await globalPrefs.setBool(_recoveryCompleteKey, true)) {
      throw const JsonFileException('Could not finish backup recovery');
    }
  }

  static Future<void> _useRecoveryStore() async {
    final documents = await getApplicationDocumentsDirectory();
    // `v1` is the store used by earlier recovery builds.
    final generation = globalPrefs.getString(_recoveryGenerationKey) ?? 'v1';
    final location = recoveryLocation(
      documents.path,
      generation,
      currentExists: await Directory(
        '${documents.path}/agysha_recovery_$generation',
      ).exists(),
      legacyExists: await Directory(
        '${documents.path}/keramika_recovery_$generation',
      ).exists(),
    );
    _recoverySecureStorage = _recoveryStorageFor(
      generation,
      location.namespace,
    );
    _dir = Directory(location.path);
    _activeSecureStorage = _recoverySecureStorage;
  }

  /// Выбирает каталог и namespace восстановленного хранилища.
  ///
  /// У тех, кто уже восстановился из бэкапа до ребрендинга, данные лежат в
  /// каталоге прежнего бренда (`keramika_recovery_*`). Если новый каталог ещё
  /// не создан, а старый есть — остаёмся в нём, иначе восстановленные данные
  /// «исчезли» бы из приложения после обновления.
  @visibleForTesting
  static ({String path, String namespace}) recoveryLocation(
    String documentsPath,
    String generation, {
    required bool currentExists,
    required bool legacyExists,
  }) {
    final useLegacy = !currentExists && legacyExists;
    return (
      path:
          '$documentsPath/${useLegacy ? 'keramika' : 'agysha'}_recovery_'
          '$generation',
      namespace: useLegacy ? 'keramika' : 'agysha',
    );
  }

  static FlutterSecureStorage _recoveryStorageFor(
    String generation, [
    String namespace = 'agysha',
  ]) => FlutterSecureStorage(
    aOptions: AndroidOptions(
      storageNamespace: '${namespace}_recovery_$generation',
      resetOnError: false,
      migrateOnAlgorithmChange: true,
      migrateWithBackup: true,
    ),
  );

  @visibleForTesting
  static void useEncryptionKeyForTesting(List<int> key) {
    if (key.length != 32) {
      throw ArgumentError.value(key.length, 'key.length', 'Must be 32 bytes');
    }
    _keyFuture = Future.value(SecretKey(List<int>.unmodifiable(key)));
  }

  @visibleForTesting
  static void resetForTesting() {
    _dir = null;
    _keyFuture = null;
    _observed.clear();
    _queues.clear();
    _queuedReads.clear();
  }

  static Future<SecretKey> _encryptionKey() =>
      _keyFuture ??= _withKeyLock(_keyName, () async {
        final stored = await _readStoredKey();
        if (stored != null) {
          try {
            final bytes = base64Decode(stored);
            if (bytes.length != 32) {
              throw const FormatException('Invalid key length');
            }
            return SecretKey(bytes);
          } catch (error) {
            throw JsonFileException(
              'The encryption key is unreadable; data was not changed',
              error,
            );
          }
        }

        if (await _hasEncryptedData()) {
          throw const JsonFileException(
            'The encryption key is missing while encrypted data exists; '
            'data was not changed',
          );
        }

        final bytes = List<int>.generate(32, (_) => _random.nextInt(256));
        await _activeSecureStorage.write(
          key: _keyName,
          value: base64Encode(bytes),
        );
        return SecretKey(bytes);
      });

  /// Читает ключ шифрования: сначала под текущим именем, затем под прежним
  /// (Keramika) и переносит найденный на текущее имя, чтобы обновление не
  /// оставило данные нечитаемыми.
  static Future<String?> _readStoredKey() async {
    final current = await _activeSecureStorage.read(key: _keyName);
    if (current != null) return current;
    final legacy = await _activeSecureStorage.read(key: _legacyKeyName);
    if (legacy == null) return null;
    await _activeSecureStorage.write(key: _keyName, value: legacy);
    return legacy;
  }

  static Future<bool> _hasEncryptedData() async {
    if (kIsWeb) {
      for (final key in globalPrefs.getKeys()) {
        final value = globalPrefs.get(key);
        if (value is String && _isEncryptedEnvelope(value)) return true;
      }
      return false;
    }

    final dir = await _directory;
    if (!await dir.exists()) return false;
    await for (final entity in dir.list()) {
      if (entity is! File ||
          (!entity.path.endsWith('.json') &&
              !entity.path.endsWith('.json.bak'))) {
        continue;
      }
      final raw = await entity.readAsString();
      if (_isEncryptedEnvelope(raw)) return true;
    }
    return false;
  }

  static bool _isEncryptedEnvelope(String raw) {
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map &&
          (decoded['format'] == _format || decoded['format'] == _legacyFormat);
    } on FormatException {
      return raw.contains(_format) || raw.contains(_legacyFormat);
    }
  }

  static Future<T> _withKeyLock<T>(
    String key,
    Future<T> Function() action,
  ) async {
    // Every intervening write, removal or other locked operation is a
    // barrier. A later reader must queue behind it, never join an older read.
    _queuedReads.remove(key);
    final previous = _queues[key] ?? Future<void>.value();
    final gate = Completer<void>();
    _queues[key] = gate.future;
    await previous;
    try {
      if (kIsWeb) return await action();

      final dir = await _directory;
      await dir.create(recursive: true);
      final handle = await File(
        '${dir.path}/.$key.lock',
      ).open(mode: FileMode.append);
      try {
        await handle.lock(FileLock.exclusive);
        try {
          return await action();
        } finally {
          await handle.unlock();
        }
      } finally {
        await handle.close();
      }
    } finally {
      gate.complete();
      if (identical(_queues[key], gate.future)) _queues.remove(key);
    }
  }

  static Future<String?> read(String key) {
    final queued = _queuedReads[key];
    if (queued != null) return queued;

    // Share only the immutable result of readers waiting for the same lock.
    // Once disk access starts a later caller must observe external changes.
    late final Future<String?> result;
    void detach() {
      if (identical(_queuedReads[key], result)) _queuedReads.remove(key);
    }
    result = _withKeyLock(key, () async {
      detach();
      final value = await _readPlainLocked(key);
      _observed[key] = value;
      return value;
    }).whenComplete(detach);
    return _queuedReads[key] = result;
  }

  static Future<void> write(String key, String value) async {
    final hasBase = _observed.containsKey(key);
    await _write(
      key,
      value,
      base: _observed[key],
      hasBase: hasBase,
      updateObserved: true,
    );
  }

  /// Writes against the exact document previously loaded by the caller.
  ///
  /// Returns the persisted document, including any safely merged external
  /// changes. Callers should advance their snapshot only when it matches the
  /// value represented by their in-memory state.
  static Future<String> writeWithSnapshot(
    String key,
    String value,
    String? base,
  ) => _write(key, value, base: base, hasBase: true, updateObserved: false);

  /// Как [writeWithSnapshot], но переживает гонку писателей: если файл уже
  /// создан другим виджетом (например, история чата пишется и из основного
  /// чата, и из плавающего окошка), снимок перечитывается и запись
  /// повторяется один раз вместо ошибки «не удалось сохранить локальные
  /// данные» на экране.
  static Future<String> writeWithSnapshotRetrying(
    String key,
    String value,
    String? base,
  ) async {
    try {
      return await writeWithSnapshot(key, value, base);
    } on JsonFileConflictException {
      final fresh = await read(key);
      return writeWithSnapshot(key, value, fresh);
    }
  }

  /// Запись «поверх» — без слияния с тем, что уже лежит на диске.
  ///
  /// Нужна только для осознанных удалений (например, «Очистить чат»).
  /// Обычная запись сливает копии двух движков, а для удаления это неверно:
  /// недостающий в локальной копии элемент считается удалением, и при
  /// одновременной записи из второго движка слияние либо возвращало
  /// стёртые сообщения, либо падало конфликтом — старый файл оставался на
  /// диске, и чат после очистки «восстанавливался» сам.
  static Future<String> writeReplacing(String key, String value) async {
    try {
      jsonDecode(value);
    } catch (error) {
      throw JsonFileException(
        'Refusing to store invalid JSON for "$key"',
        error,
      );
    }
    return _withKeyLock(key, () async {
      final current = await _readPlainLocked(key);
      if (current != value) await _persistPlainLocked(key, value);
      _observed[key] = value;
      return value;
    });
  }

  /// An atomic read–modify–write for data with explicit merge rules.
  /// A null result leaves the stored document untouched.
  static Future<void> mutate(String key, String? Function(String?) transform) =>
      _withKeyLock(key, () async {
        final current = await _readPlainLocked(key);
        final next = transform(current);
        if (next == null || next == current) return;
        jsonDecode(next);
        await _persistPlainLocked(key, next);
        _observed[key] = next;
      });

  static Future<String> _write(
    String key,
    String value, {
    required String? base,
    required bool hasBase,
    required bool updateObserved,
  }) async {
    try {
      jsonDecode(value);
    } catch (error) {
      throw JsonFileException(
        'Refusing to store invalid JSON for "$key"',
        error,
      );
    }

    return _withKeyLock(key, () async {
      final current = await _readPlainLocked(key);
      var resolved = value;
      final externalChange = current != base;
      if (externalChange) {
        if (!hasBase || base == null || current == null) {
          throw JsonFileConflictException(
            'Concurrent change detected for "$key"; newer data was preserved',
          );
        }
        resolved = _mergeConcurrentJson(key, base, value, current);
      }

      if (current != resolved) await _persistPlainLocked(key, resolved);
      if (updateObserved) {
        // Readers in the same engine may still hold an older in-memory copy.
        // Their explicit snapshot writes remain protected by their own base.
        _observed[key] = externalChange ? base : resolved;
      }
      return resolved;
    });
  }

  static Future<String?> _readPlainLocked(String key) async {
    String? raw;
    if (kIsWeb) {
      raw = globalPrefs.getString(key);
    } else {
      final dir = await _directory;
      await dir.create(recursive: true);
      final file = File('${dir.path}/$key.json');
      final backup = File('${file.path}.bak');
      if (!await file.exists() && await backup.exists()) {
        await backup.rename(file.path);
      }
      if (await file.exists()) raw = await file.readAsString();
    }
    if (raw == null) {
      _plainCache.remove(key);
      return null;
    }

    final cipherKey = await _encryptionKey();
    final cached = _plainCache[key];
    if (cached != null && cached.$1 == raw && _cacheMatchesKey(cipherKey)) {
      return cached.$2;
    }

    final decoded = await _decode(key, raw);
    _rememberPlain(key, raw, decoded.$1, cipherKey);
    if (!decoded.$2) await _persistPlainLocked(key, decoded.$1);
    return decoded.$1;
  }

  static Future<(String, bool)> _decode(String key, String raw) async {
    dynamic parsed;
    try {
      parsed = jsonDecode(raw);
    } catch (error) {
      throw JsonFileException(
        'Stored value for "$key" is not valid JSON',
        error,
      );
    }

    if (parsed is Map &&
        (parsed['format'] == _format || parsed['format'] == _legacyFormat)) {
      try {
        final box = SecretBox(
          base64Decode(parsed['ciphertext'] as String),
          nonce: base64Decode(parsed['nonce'] as String),
          mac: Mac(base64Decode(parsed['mac'] as String)),
        );
        final key = await _encryptionKey();
        final String plain;
        if (!kIsWeb && raw.length >= _isolateThreshold) {
          final keyBytes = await key.extractBytes();
          plain = await Isolate.run(
            () => _decryptEnvelope(
              base64Encode(box.cipherText),
              base64Encode(box.nonce),
              base64Encode(box.mac.bytes),
              keyBytes,
            ),
          );
        } else {
          plain = utf8.decode(await _cipher.decrypt(box, secretKey: key));
        }
        return (plain, true);
      } catch (error) {
        throw JsonFileException(
          'Could not decrypt "$key"; original data was left untouched',
          error,
        );
      }
    }
    return (raw, false);
  }

  /// Кладёт разобранный текст в кеш, ограничивая его парой мегабайт: файлы
  /// данных маленькие, а история чата не должна разрастаться в памяти.
  static void _rememberPlain(
    String key,
    String raw,
    String plain,
    SecretKey cipherKey,
  ) {
    if (!identical(_plainCacheKey, cipherKey)) {
      _plainCache.clear();
      _plainCacheKey = cipherKey;
    }
    if (plain.length > 2 * 1024 * 1024) {
      _plainCache.remove(key);
      return;
    }
    _plainCache[key] = (raw, plain);
  }

  static bool _cacheMatchesKey(SecretKey cipherKey) =>
      identical(_plainCacheKey, cipherKey);

  static Future<void> _persistPlainLocked(String key, String value) async {
    final encrypted = await _encode(value);
    _rememberPlain(key, encrypted, value, await _encryptionKey());
    if (kIsWeb) {
      if (!await globalPrefs.setString(key, encrypted)) {
        throw JsonFileException('Could not persist "$key"');
      }
      return;
    }

    final dir = await _directory;
    await dir.create(recursive: true);
    final target = File('${dir.path}/$key.json');
    final temp = File(
      '${target.path}.$pid.${DateTime.now().microsecondsSinceEpoch}.tmp',
    );
    await temp.writeAsString(encrypted, flush: true);
    try {
      await temp.rename(target.path);
    } on FileSystemException catch (error) {
      if (!Platform.isWindows || !await target.exists()) {
        throw JsonFileException('Could not atomically replace "$key"', error);
      }
      final backup = File('${target.path}.bak');
      if (await backup.exists()) await backup.delete();
      await target.rename(backup.path);
      try {
        await temp.rename(target.path);
      } catch (replaceError) {
        if (!await target.exists() && await backup.exists()) {
          await backup.rename(target.path);
        }
        throw JsonFileException(
          'Could not replace "$key"; old data restored',
          replaceError,
        );
      }
      await backup.delete();
    } finally {
      if (await temp.exists()) await temp.delete();
    }
  }

  /// С какого размера шифрование уходит в отдельный изолят.
  ///
  /// Замер на этом же коде (AOT): 36 КБ AES-GCM — около 2.5 мс, а 1 МБ —
  /// 77 мс шифрования + 10 мс base64. Запуск изолята стоит меньше
  /// миллисекунды, поэтому мелкие документы считаем на месте, а крупные
  /// (история чата растёт до мегабайт) — на своём изоляте: иначе UI-поток
  /// стоит всё это время и кадр рвётся.
  static const int _isolateThreshold = 96 * 1024;

  static Future<String> _encode(String value) async {
    try {
      final keyBytes = await (await _encryptionKey()).extractBytes();
      if (!kIsWeb && value.length >= _isolateThreshold) {
        return await Isolate.run(() => _encryptEnvelope(value, keyBytes));
      }
      return await _encryptEnvelope(value, keyBytes);
    } catch (error) {
      throw JsonFileException('Could not encrypt JSON data', error);
    }
  }

  static Future<void> remove(String key) => _withKeyLock(key, () async {
    final current = await _readPlainLocked(key);
    if (_observed.containsKey(key) && current != _observed[key]) {
      throw JsonFileConflictException(
        'Concurrent change detected for "$key"; newer data was preserved',
      );
    }
    if (kIsWeb) {
      await globalPrefs.remove(key);
    } else {
      final dir = await _directory;
      final file = File('${dir.path}/$key.json');
      if (await file.exists()) await file.delete();
      final backup = File('${file.path}.bak');
      if (await backup.exists()) await backup.delete();
    }
    _observed[key] = null;
  });

  static String _canonical(dynamic value) {
    dynamic normalize(dynamic item) {
      if (item is Map) {
        final keys = item.keys.cast<String>().toList()..sort();
        return <String, dynamic>{
          for (final key in keys) key: normalize(item[key]),
        };
      }
      if (item is List) return item.map(normalize).toList();
      return item;
    }

    return jsonEncode(normalize(value));
  }

  static bool _equal(dynamic a, dynamic b) => _canonical(a) == _canonical(b);

  static String _mergeConcurrentJson(
    String key,
    String base,
    String local,
    String remote,
  ) {
    try {
      return jsonEncode(
        _mergeValue(
          key,
          jsonDecode(base),
          jsonDecode(local),
          jsonDecode(remote),
        ),
      );
    } on JsonFileException {
      rethrow;
    } catch (error) {
      throw JsonFileConflictException('Cannot safely merge "$key": $error');
    }
  }

  @visibleForTesting
  static String mergeConcurrentJsonForTesting(
    String key,
    String base,
    String local,
    String remote,
  ) => _mergeConcurrentJson(key, base, local, remote);

  static dynamic _mergeValue(
    String key,
    dynamic base,
    dynamic local,
    dynamic remote,
  ) {
    if (_equal(local, base)) return remote;
    if (_equal(remote, base) || _equal(local, remote)) return local;
    if (base is Map && local is Map && remote is Map) {
      final result = <String, dynamic>{};
      final keys = <String>{
        ...base.keys.cast<String>(),
        ...local.keys.cast<String>(),
        ...remote.keys.cast<String>(),
      };
      for (final field in keys) {
        final slot = _mergeSlot(
          key,
          (base.containsKey(field), base[field]),
          (local.containsKey(field), local[field]),
          (remote.containsKey(field), remote[field]),
        );
        if (slot.$1) result[field] = slot.$2;
      }
      return result;
    }
    if (base is List && local is List && remote is List) {
      return _mergeLists(key, base, local, remote);
    }
    throw JsonFileConflictException(
      'Overlapping edits for "$key"; newer data was preserved',
    );
  }

  static (bool, dynamic) _mergeSlot(
    String key,
    (bool, dynamic) base,
    (bool, dynamic) local,
    (bool, dynamic) remote,
  ) {
    if (_sameSlot(local, base)) return remote;
    if (_sameSlot(remote, base) || _sameSlot(local, remote)) return local;
    if (base.$1 && local.$1 && remote.$1) {
      return (true, _mergeValue(key, base.$2, local.$2, remote.$2));
    }
    throw JsonFileConflictException(
      'Concurrent add/remove conflict for "$key"; newer data was preserved',
    );
  }

  static bool _sameSlot((bool, dynamic) a, (bool, dynamic) b) =>
      a.$1 == b.$1 && (!a.$1 || _equal(a.$2, b.$2));

  static String _identity(dynamic item) {
    if (item is Map) {
      final id = item['id'];
      if (id is String && id.isNotEmpty) return 'id:$id';
      final ts = item['ts'];
      if (ts is num) return 'ts:$ts:${item['isUser']}:${item['text']}';
    }
    return 'value:${_canonical(item)}';
  }

  /// Ключи списка с учётом повторов: у двух одинаковых сообщений без
  /// метки времени (или двух одинаковых «value») ключ один и тот же, и
  /// раньше слияние падало с конфликтом — из-за этого общий чат Ады
  /// терял историю при записи из второго движка. Повтор получает
  /// суффикс `#2`, `#3`, … в порядке появления.
  static List<String> _identities(List<dynamic> items) {
    final counts = <String, int>{};
    final ids = <String>[];
    for (final item in items) {
      final id = _identity(item);
      final n = (counts[id] ?? 0) + 1;
      counts[id] = n;
      ids.add(n == 1 ? id : '$id#$n');
    }
    return ids;
  }

  static Map<String, dynamic> _index(List<dynamic> items) {
    final ids = _identities(items);
    final indexed = <String, dynamic>{};
    for (var i = 0; i < items.length; i++) {
      indexed[ids[i]] = items[i];
    }
    return indexed;
  }

  static List<dynamic> _mergeLists(
    String key,
    List<dynamic> base,
    List<dynamic> local,
    List<dynamic> remote,
  ) {
    final b = _index(base);
    final l = _index(local);
    final r = _index(remote);
    final bo = _identities(base);
    final lo = _identities(local);
    final ro = _identities(remote);
    final shared = bo
        .where((id) => l.containsKey(id) && r.containsKey(id))
        .toList();
    final localShared = lo
        .where((id) => b.containsKey(id) && r.containsKey(id))
        .toList();
    final remoteShared = ro
        .where((id) => b.containsKey(id) && l.containsKey(id))
        .toList();
    final localMoved = !_sameOrder(localShared, shared);
    final remoteMoved = !_sameOrder(remoteShared, shared);
    if (localMoved && remoteMoved && !_sameOrder(localShared, remoteShared)) {
      throw JsonFileConflictException(
        'Concurrent reorder conflict for "$key"; newer data was preserved',
      );
    }

    final merged = <String, dynamic>{};
    for (final id in <String>{...b.keys, ...l.keys, ...r.keys}) {
      final slot = _mergeSlot(
        key,
        (b.containsKey(id), b[id]),
        (l.containsKey(id), l[id]),
        (r.containsKey(id), r[id]),
      );
      if (slot.$1) merged[id] = slot.$2;
    }
    final order = <String>[];
    final seen = <String>{};
    for (final id in [...(localMoved ? lo : ro), ...ro, ...lo]) {
      if (merged.containsKey(id) && seen.add(id)) order.add(id);
    }
    return order.map((id) => merged[id]).toList();
  }

  static bool _sameOrder(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// Шифрует значение в конверт формата JsonFile. Живёт отдельно от класса,
/// чтобы его можно было выполнить в изоляте (замыкание не должно трогать
/// состояние класса — только переданные байты).
Future<String> _encryptEnvelope(String value, List<int> keyBytes) async {
  final box = await DartAesGcm.with256bits().encrypt(
    utf8.encode(value),
    secretKey: SecretKey(keyBytes),
  );
  return jsonEncode({
    'format': JsonFile._format,
    'nonce': base64Encode(box.nonce),
    'ciphertext': base64Encode(box.cipherText),
    'mac': base64Encode(box.mac.bytes),
  });
}

/// Обратная операция для изолята: те же base64-поля конверта → открытый текст.
Future<String> _decryptEnvelope(
  String ciphertext,
  String nonce,
  String mac,
  List<int> keyBytes,
) async {
  final clear = await DartAesGcm.with256bits().decrypt(
    SecretBox(
      base64Decode(ciphertext),
      nonce: base64Decode(nonce),
      mac: Mac(base64Decode(mac)),
    ),
    secretKey: SecretKey(keyBytes),
  );
  return utf8.decode(clear);
}
