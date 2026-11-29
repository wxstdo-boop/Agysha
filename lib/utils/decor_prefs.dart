import 'ambient_loop.dart';
import '../services/prefs.dart';

/// Ключ тумблера «Фон и декор: остановить» в панели «Плавность».
const String kDecorFrozenKey = 'decor_frozen';

/// Прочитать сохранённое значение и применить к часам декора.
///
/// Отдельная функция, чтобы панель и старт приложения делали ровно одно и то
/// же: тумблер гасит часы целиком (ни одного кадра от декора), а снятая
/// галочка возвращает их на ближайшем касании.
Future<void> applyDecorFrozen(bool value) async {
  setDecorFrozen(value);
  await globalPrefs.setBool(kDecorFrozenKey, value);
}
