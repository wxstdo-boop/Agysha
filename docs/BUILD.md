# Сборка и разработка

## Что нужно

| Инструмент | Версия |
|---|---|
| Flutter | 3.50.1 (эта версия закреплена в CI) |
| Dart | 3.12+ (тянется из Flutter) |
| JDK | 17 (версия CI) |
| Android SDK | compileSdk **37** |
| Android device | API 26+ (Android 8.0) |

Проверить окружение:

```bash
flutter doctor
flutter --version
```

## Зависимости

```bash
flutter pub get --enforce-lockfile
```

Два плагина берутся не из pub, а из локальных форков в `third_party/`:

| Плагин | Почему форк |
|---|---|
| `flutter_overlay_window` | Публичная версия не регистрирует плагины (`shared_preferences`, `path_provider`) внутри оверлейного движка. Без этого в мини-окошке Ады пустая история и ИИ не отвечает. |
| `flutter_keyboard_visibility` | Версия 6.0.0 из pub собирает android-библиотеку с `compileSdk 31` и падает на метаданных AAR (androidx требует 33+). Форк поднят до 36. |

Оба форка менять без нужды не стоит — правки в них ломают сборку приложения.

## Запуск

```bash
flutter run                      # на подключённом устройстве
flutter run -d chrome            # в браузере
flutter run --release            # release-сборка на устройство
```

## Сборка

### APK под один ABI (быстрее, для установки на телефон)

```bash
flutter build apk --release --split-per-abi --target-platform android-arm64
```

Результат — `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`.

### APK для всех ABI

```bash
flutter build apk --release --split-per-abi
```

### App Bundle (для Google Play)

```bash
flutter build appbundle --release
```

### Web (для отладки UI без телефона)

```bash
flutter build web --release
python3 tool/web_server.py     # http://127.0.0.1:8081 без кэша
```

`tool/web_server.py` отдаёт `build/web` с заголовками `no-store`, чтобы
изменения не застревали в кэше. Данные на web идут в `localStorage`
(`lib/services/json_file.dart` проверяет `kIsWeb`).

## Установка по ADB

```bash
adb install -r build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
```

Если ADB отвечает `INSTALL_FAILED_VERSION_DOWNGRADE`, на устройстве уже стоит
сборка с большим `versionCode`. Установите APK той же или более новой версии.
Для проверки старой сборки используйте отдельное тестовое устройство или эмулятор:
удаление установленного приложения может стереть локальные данные.
Версию в `pubspec.yaml` поднимает релизный процесс, см. [RELEASE.md](RELEASE.md).

## Подпись релизной сборки

Файл `android/key.properties` нужен Gradle для release-сборки и **никогда не
коммитится** (он в `.gitignore`):

```properties
storePassword=...
keyPassword=...
keyAlias=...
storeFile=keystore.jks
```

При `storeFile=keystore.jks` Gradle читает ключ из
`android/app/keystore.jks`. Путь к ключу разрешается относительно
`android/app/`.

## Проверка качества

```bash
flutter analyze
flutter test --concurrency=1
python3 tool/docs_sync.py --check
python3 tool/check_test_sources.py
```

Настройки `flutter_lints` подключены в `analysis_options.yaml`.

## Структура репозитория

```
lib/           код приложения
android/       нативная часть (Kotlin)
assets/        звуки, шрифт Caveat, логотип
shaders/       GLSL-шейдеры (film grain)
test/          тесты
tool/          служебные скрипты: скриншоты для каталогов, заметки к релизу,
               чистка релизов, локальный веб-сервер
third_party/   локальные форки плагинов
```

Для разовых скриптов, логов и снимков используй игнорируемый каталог
`scratch/` в корне проекта.

## Если что-то сломалось

**`A problem occurred evaluating android/app` после смены JDK**
Сбросить кэш Gradle:

```bash
(cd android && ./gradlew --stop)
tool/clean_disk.sh --apply
flutter pub get --enforce-lockfile
flutter run
```

**Оверлей Ады пустой, история пустая, ИИ не отвечает**
Почти всегда — репозиторий собран без локального форка
`flutter_overlay_window`, либо в его `pubspec.yaml` не прописаны
`shared_preferences` и `path_provider`. Сверься с `third_party/`.

**Приложение не переживает перезагрузку**
Проверь `RECEIVE_BOOT_COMPLETED` в `AndroidManifest.xml` и что
`AlarmReceiver` объявлен в `<receiver>` с экспортом наружу.

**Будильник срабатывает с задержкой**
На Android 12+ нужны `SCHEDULE_EXACT_ALARM` / `USE_EXACT_ALARM`. Если
пользователь их не выдал, система даёт вольное расписание — отсюда «минута
позже, минута раньше».

### Упаковка ресурсов Android

Для APK с голосом CI выполняет `python3 tool/pack_voice.py "$RUNNER_TEMP/voice-assets"`
и передаёт этот каталог в Gradle через `AGYSHA_VOICE_ASSETS`. Локально без
переменной используется исходный ONNX. Приложение проверяет размер и SHA-256
распакованной модели перед установкой.

После изменения исходных PNG обновите файлы приложения без потерь через ImageMagick.

```bash
for a in picker music_velvet splash_velvet; do
  magick "assets/$a.png" -define webp:lossless=true -define webp:exact=true -define webp:method=6 "assets/$a.webp"
done
```

После генерации значков обновите полупрозрачную текстуру Android без потерь.

```bash
magick assets/ic_launcher_velvet.png -define webp:lossless=true -define webp:exact=true -define webp:method=6 android/app/src/main/res/drawable/ic_launcher_velvet.webp
```
