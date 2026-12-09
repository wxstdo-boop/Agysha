# Agysha — заметки по репозиторию

Сборка для проверки на устройстве:

```bash
flutter build apk --release --split-per-abi --target-platform android-arm64
adb install -r build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
```

`flutter` и `adb` должны быть в `PATH`; путь к локальному SDK — в
`android/local.properties` (файл не коммитится).

## Идентификаторы проекта (переименование 2026-11)

Приложение называется **Agysha** (прежнее имя — Keramika). Android-пакет
`com.wetcorp.agysha` (был `com.wetidom.keramika`), репозиторий
`wxstdo-boop/Agysha` (GitHub капитализирует первую букву; старые ссылки
редиректят). При переименовании менять СИНХРОННО:

- `android/app/build.gradle.kts` — `namespace` и `applicationId`;
- каталог `android/app/src/main/kotlin/com/wetcorp/agysha/` + `package`-строки
  во всех `.kt`, строки `MethodChannel`/action'ов и `-keep` в `proguard-rules.pro`;
- в Dart все `MethodChannel('com.wetcorp.agysha/...')` (main, alarm_scheduler,
  notification_service, haptics, installer, screen_reader_service,
  android_settings) — рассинхрон канала даёт молчаливо нерабочие будильники;
- `kUpdateRepoOwner`/`kUpdateRepoName` в `lib/services/update_service.dart` —
  от них зависит автообновление; ссылка в Настройках (`settings_screen.dart`);
- рецепт F-Droid `fdroid/metadata/com.wetcorp.agysha.yml` (имя файла = package id).

Бренд-токены по всему дереву: `Agysha`/`agysha`/`AGYSHA_` в текстах, путях
(`assets/agysha.png`, `lib/widgets/icons/agysha_icons.dart`, префикс иконок
`Ag`/`kAg`), идентификаторах хранилища (`agysha-json-v1`,
`agysha_database_key_v1`, `agysha_recovery_*`), именах каналов уведомлений
(`agysha_alarm`, `agysha_rc`, `agysha_main`), именах APK-ассетов
(`Agysha-<ver>-<abi>.apk`), keystore (`agysha-release.jks`, alias `agysha`;
сертификат внутри остался `CN=Keramika` — сверять по отпечатку, не по CN).

Исключение — обратная совместимость хранилища в `lib/services/json_file.dart`:
константы `_legacyFormat`/`_legacyKeyName` (`keramika-json-v1`,
`keramika_database_key_v1`) намеренно оставлены и должны читаться. У тех, кто
обновился с Keramika, файлы и ключ шифрования записаны под старыми именами;
без чтения legacy-значений приложение сочло бы хранилище пустым, сгенерировало
новый ключ и потеряло привычки, задачи и будильники. Не «вычищай» их при
ребрендинге — это регресс-тест `reads envelopes written under the legacy
Keramika format` в `test/json_file_test.dart`.

## Старт: свежий запуск — это не «возврат в задачу»

- `_startApp` гасит нативную метку `task_closed` ДО первого `resumed`.
  Свежий запуск Dart — новое дерево; остаточная метка (смахивание из
  недавних при живом движке `audio_service`) иначе заставляет `_onResumed`
  вызвать `refreshApp` прямо во время сплэша — мигание и пустой экран.
- Сплэш обязан уйти даже без кадров: страховочный `Timer` ставится в
  `initState`, а `_startTicker` дополнительно стартует ход через 400 мс,
  если post-frame потерян. `_goHome` повторяется таймером, пока навигатор
  не поднимется (post-frame не годится: окно может не рисовать).
- PIN при возврате из фона ставится синхронно, ДО `consumeTaskClosed` и
  прочих platform-вызовов (`_relockIfNeeded`), иначе контент мелькает.
- `_AlarmBootHost` читает будильник с таймаутом 5 с: пустой `Scaffold` —
  это и есть «пустой экран вместо сплэша» при старте по будильнику.

## Linux dev sandbox (agent environment)

No Flutter and no Android SDK are preinstalled, and the sandbox can be wiped
mid-session. Recipe that works here (pin the version — the project needs
Dart >= 3.12, so 3.35.x is too old). Install the SDK under `/workspace`, NOT
under the home directory: a mid-session sandbox wipe clears `/home` and `/tmp`
but keeps `/workspace`, so a `/workspace` SDK survives and only needs
`export PATH` again:

```
mkdir -p /workspace/sdk_tmp && cd /workspace/sdk_tmp
curl -sL -o f.tar.xz https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_3.50.1-stable.tar.xz
tar xf f.tar.xz && rm f.tar.xz
export PATH="/workspace/sdk_tmp/flutter/bin:$PATH"
git config --global --add safe.directory /workspace/sdk_tmp/flutter
```

Then `flutter pub get && flutter analyze && flutter test`. Android SDK/Java are
absent, so `flutter build apk` cannot run here — releases come from CI only.

Note: a mid-session wipe can clear `/tmp` while the shell keeps running, so a
`/tmp` file written by one command may be gone by the next. Keep scratch files
under `/workspace` (e.g. `/workspace/project/.tmp_x`) and delete them when done.
Also: a single shell command that is too long can get silently truncated — for
long lists (icons, seed data) write a small script file and run it instead.

Visual checks without a device: render widgets to PNG in a widget test via
`RenderRepaintBoundary.toImage` + `ImageByteFormat.png`, write to `/tmp`, then
inspect with Pillow (a plain `flutter test` works; screenshots are not needed).
Note `flutter test` needs a mocked `path_provider` channel and
`SharedPreferences.setMockInitialValues` before `initPrefs()` — copy the setup
from `test/section_pill_transition_test.dart`.

Грабля визуальных проверок: `testWidgets` крутит тело теста в fake-async зоне,
поэтому РЕАЛЬНЫЙ I/O там виснет — `Directory.systemTemp.createTemp()` и любой
`await` по файловой системе не завершаются, тест уходит в `flutter test`
таймаут. Для рендера подставь в мок `path_provider` готовый путь (`/tmp`),
а PNG пиши синхронным `File(...).writeAsBytesSync`. Полноэкранные сплэш-тесты
с `pumpAndSettle()` тоже виснут — анимации там бесконечные (`repeat()`),
крути время дискретными `pump(Duration)`.

## Диск рабочего окружения

Облачный диск — 10 ГБ на всё, и `flutter build`/`flutter test` оставляют в
каждом worktree по 200–700 МБ. За несколько дней работы диск заполняется под
ноль, и следующая сборка падает уже не на коде, а на нехватке места. Поэтому
`tool/clean_disk.sh` показывает, сколько занимают `build/`, `.dart_tool/`,
`.gradle/` и `/tmp/flutter_tools.*` (около 2,4 ГБ на типичном дне), а
`tool/clean_disk.sh --apply` их удаляет: всё это восстанавливается само.
Не трогаем `.git`, исходники, `../backups` и `~/.pub-cache`. Перед тем как
оставить worktree «на потом», прогоняем `--apply` — иначе завтра не хватит
места на сборку.

## Версии пакетов и build-system

- `compileSdk` задан в ДВУХ местах и должен совпадать: `android/app/build.gradle.kts`
  и `android/build.gradle.kts` (там же `flutter.compileSdkVersion` для плагинов).
- `flutter_local_notifications` 23 требует `compileSdk 37`; его же тянут
  плагины (`file_picker` и т.п.). AGP под 37: **9.1.1** (9.0.1 не тянет),
  ему нужен **Gradle ≥ 9.3.1**. CI на JDK 17 запускает их без правок.
- `dynamic_color` держим на **1.9.x**: 2.x ушёл на пакет `material_ui`
  (второй `ColorScheme`), обновление — отдельная проверка совместимости.
- Flutter **3.50.1** (Dart 3.14) объявил `package:flutter/material.dart`
  устаревшим в пользу пакета `material_ui`. Проект уже на `material_ui`,
  поэтому `flutter analyze` строгий: info и warning тоже валят сборку
  (`--no-fatal-infos` из CI убран). Держим ноль замечаний.
- `flutter_secure_storage` 11 поднял minSdk до 23 и мигрирует алгоритм
  шифрования сам; ключ в Keystore не теряем (`resetOnError=false`).
- Локальная проверка сборки: JDK 17 (не 21) + Android SDK в `/workspace`,
  `android/key.properties` + `keystore.jks` (оба в `.gitignore`).

## CI (GitHub Actions): грабли, на которые уже наступали

Релизы собирает `.github/workflows/ship.yml` (push в `main`) и `release.yml`
(по тегу `v*`). Оба падали по двум независимым причинам — не повторяй:

1. **Память Gradle.** `android/gradle.properties` подогнан под домашнюю
   машину (~8 ГБ RAM): `-Xmx1024m`, `workers.max=1`. На раннере этого мало —
   `assembleRelease` умирает с `the JVM garbage collector is thrashing`.
   Лечится шагом «Настройки Gradle для CI»: поднимает heap до `-Xmx4g`
   **только в CI**, локальные настройки не трогает.
2. **Пустые секреты подписи.** Если `KEYSTORE_BASE64` / `STORE_PASSWORD` /
   `KEY_PASSWORD` / `KEY_ALIAS` не заданы, падает
   `KeytoolException: Failed to read key  from store ".../keystore.jks":
   Tag number over 30 is not supported` на `:app:packageRelease`. Обрати
   внимание на пустое имя ключа — это признак пустого файла, а не битого
   keystore. Шаг «Распаковать keystore» теперь проверяет вход и падает сразу
   с внятным `::error::`.

Секреты не заданы — сборка не подпишется, релиз не выйдет, автообновление в
приложении (`lib/services/update_service.dart` читает `releases/latest`) не
сработает. Проверить, что релиз реально есть:
`curl -s .../repos/wxstdo-boop/agysha/releases/latest` (пустой тег-лист =
релизов нет).

Keystore проекта: `agysha-release.jks`, alias `agysha`, сертификат
`CN=Keramika` (PKCS12, несмотря на расширение `.jks`; CN не переименовывали,
чтобы не менять подпись). В рабочем дереве его
нет — он в `.gitignore` и должен лежать только локально у владельца и в
секретах репозитория.

Отпечаток для сверки подписи (должен совпасть у собранного APK):
`4B:48:38:78:6F:5D:00:29:75:F4:51:B2:C9:6B:62:91:5D:74:1D:49:0D:24:F3:D6:9F:3A:0A:F0:45:4E:12:1D`
(CN=Keramika, действует до 2053-12-13; проверено на `v1.6.420+45496`).

### Релизная цепочка: кто кого страхует

Сборка одна — `release.yml` (reusable). Её зовут три входа: `ship.yml`
(push в main), `release-on-tag.yml` (тег `v*`) и `release-watchdog.yml`
(догон пропущенного релиза). Внутри `release.yml` уже стоит
`timeout-minutes: 35` на job и до трёх попыток `flutter build apk`: раньше
зависший Gradle держал прогон ~3 часа, и релиз просто не выходил.

`release-watchdog.yml` раз в 30 минут сравнивает `version` из `pubspec.yaml`
на main с `releases/latest` и при разрыве зовёт `release.yml` с версией из
main. Грабли, на которых он уже стоял мёртвым (не повторять):

- подсчёт активных прогонов через `grep -cE 'ship|release'` считал сам
  watchdog: его имя `release-watchdog` содержит `release`, поэтому
  «активный прогон» находился всегда и цикл заканчивался выходом. Теперь
  имена сравниваются точно (`^(ship|release|release-on-tag)$`), а свой
  `run_id` исключается;
- запросы к `api.github.com` шли без токена. На общих IP раннеров лимит
  60/час выбирается мгновенно, `releases/latest` отдавал ошибку, версия
  последнего релиза считалась нулевой → попытка опубликовать уже вышедший
  релиз. Теперь запросы авторизованы, а любая ошибка API = «пропустить
  цикл», а не «публиковать»;
- job `publish` брал значения как `needs.check.missing` / `needs.check.name`.
  Такого пути не существует (нужно `needs.check.outputs.missing`), выражение
  молча даёт null, условие всегда false — job не запускался никогда, даже
  когда check решал «релиза нет».

Та же болезнь была в `release-on-tag.yml`: job `release` не объявлял
`outputs:`, поэтому в `publish` уезжали пустые `version_name` /
`version_code` и релиз по тегу собирался с версией «+». Проверять оба файла
стоит `actionlint` — он ловит именно эти «undefined property» без запуска:

```
actionlint .github/workflows/
```

`release-alert.yml` закрывает «никто не знает, что релиз не вышел»: на
`workflow_run` от ship / release / release-on-tag с провалом открывает
issue «Релиз не вышел — автоалерт» (и дополняет его ссылками на новые
прогоны), на первом успехе — закрывает. Секретов не требует, работает на
штатном `GITHUB_TOKEN` с `issues: write`.

Побочный эффект, который стоит помнить: **force-push в main тоже запускает
ship** (paths-фильтр видит изменённые файлы во всей переписанной истории) и
выпускает релиз с бампом версии, даже если код не менялся. После переписи
истории так и вышло — v1.6.79+45151 собралась «на пустом месте». Force-push
в main — это всегда релиз.

**Пуш без изменений для человека релиз не выпускает.** Если после фильтра
`tool/release_notes.sh` заметок не осталось (только `docs:`, `test:`, `ci:`),
bump ставит `skip=true`, а `publish` не запускается. Раньше здесь
подставлялась заглушка «Обновление и мелкие улучшения», `check_notes.py` её
отбрасывал, и каждый docs-пуш давал красный ship плюс issue автоалерта —
при этом выпускать было нечего. Версия в `pubspec.yaml` в этом случае не
бампится, поэтому `release-watchdog` тоже молчит. Ручной запуск без заметок
падает сразу с просьбой заполнить `notes`: заглушку в тело релиза всё равно
не пропустит проверка.

**Не пушить в main, пока ship собирает релиз.** Тег ставится на тот коммит,
который в этот момент лежит в main, а не на `release: v…`. Один раз пуш
`docs:` во время сборки поставил тег `v1.6.460+45536` на документационный
коммит: версия в `pubspec.yaml` совпадала, F-Droid не пострадал, но тег
перестал указывать на сам релизный коммит. Дождитесь зелёного ship.

### Диагностика подписи без локального keytool

Локально нет Java/keytool — использовать `openssl` и Python `cryptography`.
Быстрая проверка, что залитый keystore и пароли верны (секреты читаются из
env, значения не печатать — только длины и sha256):

```bash
printf '%s' "$KEYSTORE_BASE64" | base64 -d > /tmp/ks.jks
openssl pkcs12 -in /tmp/ks.jks -passin "pass:$STORE_PASSWORD" -nokeys -legacy
```

Подпись готового APK (v2-схема, `META-INF` пуст) проверяется так:
`python3 -c` скан DER-сертификатов в хвосте APK через
`openssl x509 -inform DER -fingerprint -sha256`. Сравнить с отпечатком выше.

Грабли, уже пойманные на живых прогонах:

- `SP length : 13` вместо 12 → в секрете `STORE_PASSWORD` оказался лишний
  символ (например, подчёркивание). Секреты **не** тримятся и не
  нормализуются: вставлять ровно то, что задано;
- `keystore password was incorrect` при верном keystore = опечатка в
  `STORE_PASSWORD`; `Failed to read key *** from store` при непустом alias =
  опечатка в `STORE_PASSWORD`/`KEY_PASSWORD`;
- пароль не хранить в репозитории и не подбирать по хешу из документации:
  значения живут только в секретах GitHub и локально у владельца.

### Секреты подписи в истории

**История переписана 2026-10-27.** `android/key.properties` и
`android/app/agysha-release.jks` вычищены из всех коммитов, ветвей и тегов
(`git-filter-repo --invert-paths`, 16 ветвей + 18 тегов force-push). Проверка
после переписи: `git log --all -- <пути>` пуст, `git rev-list --all --objects`
не содержит этих путей, старые SHA (`8925a78` и соседние) с GitHub больше не
фетчатся. Локальные теги и remote-tracking ветки перетянуты на новые SHA,
reflog прочищен, `gc --prune=now` собран.

**Ключ при этом НЕ заменён — решение владельца от 2026-10-27: риск принят.**
Это значит: кто успел склонировать/скачать историю до переписи, у того ключ
остался, и он по-прежнему подписывает релизы (отпечаток выше). Перепись
закрывает доступ для новых клонов, но не отзывает ключ. Если решение
пересмотрят — `scripts\rotate-keystore.ps1`, цена описана в его шапке.

Ничего из этого не класть в рабочее дерево и в документацию: ни пароли,
ни base64 keystore, ни путь его достать из истории.

Проверено на релизе `v1.6.63+45135`: сертификат APK из `releases/latest`
совпадает с отпечатком выше, то есть ключ подписи действительно тот же,
что утёк. Обновление поверх установленного приложения проходит.

Что осталось на потом (сделать руками, когда дойдут руки):

- попросить поддержку GitHub вычистить кэш старых объектов по SHA
  (Settings -> Support). После переписи старые коммиты уже не фетчатся,
  но внутренний кэш GitHub может отдавать их по прямой ссылке;
- все, у кого был клон или форк, должны переклонировать: их `push` без
  `--force` вернёт вычищенные объекты обратно;
- открытые PR после force-push стали «висеть» на несуществующих базовых
  коммитах — dependabot пересоздаст свои, остальные закрыть руками.

Инструменты (оба безопасны по умолчанию, ничего не коммитят и не пушат):

- `scripts\rotate-keystore.ps1` — выпускает новый keystore (PKCS12, RSA 4096),
  кладёт старый в резерв вне репозитория, пишет `android/key.properties`,
  сохраняет `KEYSTORE_BASE64` и три пароля в файл для секретов GitHub и
  печатает SHA-256 нового сертификата. После запуска — обновить отпечаток
  выше и переложить 4 секрета репозитория.
- `scripts\rewrite-history.ps1` — зеркальный клон во временной папке,
  `git-filter-repo --invert-paths` по трём путям, проверка «ни одного
  коммита и ни одного объекта» и только по `-Execute` — `push --force`
  ветвей и тегов. Без `-Execute` это сухой прогон с отчётом.

Цена ротации: установленные сборки подписаны старым ключом, новый APK поверх
них не встанет («Приложение не установлено»), автообновление на телефонах
будет скачивать файл и падать на установке. Ротация = релиз с переустановкой
вручную, а не тихое обновление.

### Приватность репозитория ломает автообновление

Репозиторий должен оставаться **публичным**. `update_service.dart` дёргает
`releases/latest` без авторизации; для приватного репозитория GitHub отдаёт
`404`, `check()` вернёт `null`, обновления перестанут приходить молча.
`browser_download_url` тоже потребует токена. Если приватность обязательна —
нужен fine-grained токен внутри APK (`Contents: read`), что небезопасно:
токен извлекается из сборки.

## Автообновление на телефоне

- **API 403 не отменяет обновление.** Если `api.github.com` не ответил,
  `UpdateService.check` собирает выпуск из Atom-тела: имена APK и таблицу
  SHA-256. Ссылка на ассет строится из тега и имени файла, поэтому кнопка
  «Обновить» работает и при исчерпанном лимите.
- **Неудачная установка возвращает баннер.** Кнопка «Обновить» закрывает
  уведомление до скачивания; при `downloadFailed`/`installFailed`/
  `permissionNeeded` `_restoreShade` ставит его обратно, иначе нажатие
  выглядело как «ничего не произошло».
`versionCode` в `pubspec.yaml` обязан быть строго выше установленного:
Flutter при `--split-per-abi` прибавляет к нему индекс ABI (+2000 для
arm64). Приложение сравнивает сначала `versionName` (ABI-независимо), потом
`versionCode`. Скачанный APK сверяется по SHA-256 из `digest` релиза —
если `digest` нет, обновление отменяется с `FormatException`.

- **Кнопка «Обновить» в шторке и дубли баннера.** WorkManager пишет кэш
  выпуска и `update_notification_version` в СВОЁМ изоляте, а главный изолят
  держит `SharedPreferences` в памяти. Без `globalPrefs.reload()` на входе и
  на возврате из фона приложение видело старые значения: ставило второй
  баннер и не находило выпуск для кнопки. `_runUpdateFromShade` после reload
  сразу идёт в `installFromNotification`, **не** вызывая `announce` заново
  (кнопка уже закрыла баннер, повторный show/hide оставлял дубль). Нативная
  метка нажатия обрабатывается даже без payload, а на resume добирается
  через `consumeUpdateAction`; повтор пути гасит `_lastShadeUpdateAt`.

### Проверка в фоне (WorkManager)

В приложении проверка идёт только на старте и при возврате из фона, поэтому
человек, который неделю не открывает Agysha, не узнаёт о выпуске. Поэтому
`background_update_check.dart` ставит периодическую задачу WorkManager:
раз в час Android будит изолят, читает версию/ABI из prefs (нативный канал
`appInfo` в фоне недоступен), сверяет `releases/latest` и кладёт баннер в
шторку через тот же канал `agysha_updates`. Дополнительно при каждом запуске
ставится разовая «догоняющая» задача с задержкой 2 минуты
(`ExistingWorkPolicy.replace`), чтобы выпуск не ждал следующего часа, а
периодическая регистрируется с `ExistingPeriodicWorkPolicy.update` — иначе
уже стоящая задача навсегда сохраняет старую частоту. Ключ
`update_notification_version` общий с `UpdateNotice`: один выпуск — один
баннер, независимо от того, кто его показал. Пишется он ТОЛЬКО после того,
как `showUpdateAvailable` вернул `true`: при запрещённых уведомлениях или
сбое плагина выпуск остаётся неотмеченным и дойдёт в следующий прогон
(`runBackgroundUpdateCheck`). Диспетчер
(`initializeBackgroundUpdates`) регистрируется в `main()` до первого кадра:
если процесс поднят ради фоновой задачи, WorkManager ждёт именно его.

### Установка: обычный системный установщик, а НЕ сессия PackageInstaller

Установку APK запускает `Intent.ACTION_VIEW` через `FileProvider`
(`MainActivity.installWithSystemInstaller`): система сама показывает свой
экран «Установить обновление?» с проверкой Play Protect, а пользователь
подтверждает.

Раньше здесь была сессия `PackageInstaller` (`installViaSession`) с
`setRequestUpdateOwnership(true)` и разрешением `ENFORCE_UPDATE_OWNERSHIP`:
она объявляла приложение владельцем своих обновлений и убирала лишнее
подтверждение, но система начинала трактовать установку как самообновление в
обход пользователя — и на незнакомом сайдлоаде Play Protect показывал
«вредоносное приложение заблокировано». Сессию, приёмник её результата
(`InstallResultReceiver`) и разрешение `ENFORCE_UPDATE_OWNERSHIP` убрали:
цена ускорения — сама возможность обновиться.

Что осталось:

- разрешение `REQUEST_INSTALL_PACKAGES` в манифесте — без него система не
  покажет даже экран установки для APK, пришедшего из приложения;
- `FileProvider` (`${applicationId}.fileprovider`, `exported=false`,
  `grantUriPermissions=true`) — раздаёт скачанный APK системному установщику
  точечно, флагом `FLAG_GRANT_READ_URI_PERMISSION`;
- `UpdaterBridge` и приёмник результата сессии удалены вместе с самой сессией.
  Dart-метод `consumeInstallResult` остался ради формы канала и всегда отдаёт
  `null`; при обычном системном установщике итог сообщает сама система. Поток
  `Installer.listen()` + `Installer.outcomes` тоже сохранён ради формы, а
  глобальный слушатель в `main.dart` (`_watchInstallOutcome`) показывает итог,
  если он когда-нибудь появится.

Грабли, на которые не наступать: FileProvider-путь не удалять «за
ненадобностью» молча — он оставлен в манифесте неэкспортированным; при
смене ключа подписи старый APK поверх нового не встанет (см. раздел про
keystore), это `STATUS_FAILURE_INCOMPATIBLE` и он честно показывается как
ошибка. Не возвращать сессию `PackageInstaller`, `ENFORCE_UPDATE_OWNERSHIP`
и тихий путь: регресс-тест `test/trusted_update_test.dart` это ловит.

### Play Protect: «вредоносное приложение заблокировано» — не баг установщика

Диалог «Вредоносное приложение / Приложение может быть небезопасно» с
кнопкой «Всё равно установить» — это вердикт Play Protect (проверка
репутации и эвристика по возможностям приложения), а НЕ следствие того,
каким интентом мы ставим APK. Сессия `PackageInstaller` убирает ярлык
«сторонний установщик» и на части прошивок — лишнее подтверждение, но она
не «обеляет» APK перед Play Protect.

**Что уже срабатывало и что откатили.** Порядок событий в истории проекта
это подтверждает:

1. сессия `PackageInstaller` с обычным подтверждением (`USER_ACTION_REQUIRED`)
   → Play Protect показывал «требуется проверка» — терпимо, установка шла
   в одно нажатие;
2. включили тихий путь (`USER_ACTION_NOT_REQUIRED` +
   `UPDATE_PACKAGES_WITHOUT_USER_ACTION`, коммит «тихий путь владельца
   обновлений») → вердикт сменился на «вредоносное приложение
   заблокировано». Установка перестала проходить вообще;
3. добавили владение обновлениями (`setRequestUpdateOwnership` +
   `ENFORCE_UPDATE_OWNERSHIP`) → система снова увидела самообновление в обход
   пользователя, вердикт опять ужесточился. Сессию и приёмник её результата
   убрали, установку перевели на обычный `Intent.ACTION_VIEW`.

Вывод: **разрешение `UPDATE_PACKAGES_WITHOUT_USER_ACTION` и флаг
`USER_ACTION_NOT_REQUIRED` — это и есть триггер**, а не способ запуска
установки. Их вернули назад. Регресс-тест `test/trusted_update_test.dart`
теперь проверяет ОБРАТНОЕ: разрешения нет в манифесте, флаг —
`USER_ACTION_REQUIRED`, сессии `PackageInstaller` и `ENFORCE_UPDATE_OWNERSHIP`
в коде нет.

Что ещё влияет на вердикт и что в наших руках:

- **Профиль разрешений.** Набор `REQUEST_INSTALL_PACKAGES` +
  `SYSTEM_ALERT_WINDOW` (окно поверх других приложений) + служба
  спец. возможностей, читающая экран, — это возможности, по которым Play
  Protect метит незнакомые сайдлоады как «fraud/unsafe». Убрать их из
  рабочей сборки нельзя без потери функций (оверлей Ады, чтение экрана), но
  F-Droid-рецепт вырезает `REQUEST_INSTALL_PACKAGES` (и
  `ENFORCE_UPDATE_OWNERSHIP`) из манифеста, а самообновление там выключено
  `AGYSHA_NO_SELF_UPDATE`.
- **Репутация источника.** Приложения из Google Play, F-Droid и других
  каталогов Play Protect по умолчанию считает доверенными; APK «из
  интернета» — нет. Значит честное лечение не в коде приложения, а в
  распространении через каталог (F-Droid) и/или подписанные Play-релизы.
- **Подпись одним ключом.** Обновление ставится поверх только при совпадении
  подписи; после ротации ключа APK поверх старого не встанет
  (`STATUS_FAILURE_INCOMPATIBLE`), это не «блокировка Play Protect».

Никакой `--dart-define`, «подпись сертификатом Google» или «доверенный
интент» вердикт Play Protect не снимает. Убрать предупреждение «навсегда»
из чужого устройства нельзя и не нужно: пользователь либо ставит из
каталога, либо подтверждает установку один раз вручную. Если считаешь
блокировку ошибочной — есть официальная апелляция Google
(«If you believe that your app was incorrectly flagged or blocked by Google
Play Protect, file an appeal», support.google.com/googleplay/answer/2812853).

Важно про **первую** установку: первый APK ставится всегда с системным
подтверждением — тихого пути для первой установки не существует, и код этого
не обещает.

Профиль службы спец. возможностей держим минимальным: в
`res/xml/screen_reader_config.xml` объявлен только `flagDefault`, без
`flagReportViewIds` и `flagRetrieveInteractiveWindows` — код обходит дерево
от `event.source`/`rootInActiveWindow` и читает только `text` и
`contentDescription`, `getWindows()` не вызывается. Лишняя объявленная
возможность не даёт приложения ничего, но расширяет профиль до
«шпионского». Держит регресс-тест `test/accessibility_capability_test.dart`.

## Автоэкспорт бэкапа

Раз в час приложение пишет бэкап в `Download/Agysha` (Android, через нативный
MediaStore-канал `saveToDownloads` на канале `alarm_payload`), либо в
`Downloads/Agysha`/документы на десктопе. Файл — фиксированного имени, каждый
экспорт перезаписывает предыдущий; время последнего лежит в
`last_auto_export_at`, чтобы «догонять» пропущенный час после возврата из фона
(`maybeCatchUpAutoExport`).

**Бэкап — ОТКРЫТЫЙ JSON, а не шифрованный конверт.** `_performAutoExport`
зовёт `jsonEncode` и пишет UTF-8 байты как есть. Так и задумано: ключ базы
лежит в Keystore и при удалении приложения исчезает вместе с ним, поэтому
зашифрованный бэкап нельзя было бы прочитать после переустановки — а именно
для этого он и нужен. Побочный эффект: в файле лежат названия задач и
привычек, тексты проверок и **ключи ИИ** (`stringSettingKeys` включает
`setting_ai_key`, `setting_agnes_key`, `setting_gemini_key`). Файл виден
файловым менеджерам и облачным синхронизациям. Если это когда-нибудь станет
проблемой — выносить ключи из автоэкспорта или шифровать файл паролем
пользователя, а не ключом из Keystore.

Грабли, которые уже ловили:

- **Сбой записи молчал.** `_autoExportTick` глотал исключение в `debugPrint`,
  и в релизе пользователь не видел ни файла, ни причины — автоэкспорт выглядел
  «мёртвым». Теперь при РУЧНОМ включении показывается `autoExportFailed`
  (фоновый «догон» по-прежнему молчит, чтобы не спамить).
- **Удаление старой копии роняло экспорт.** После переустановки (обновление,
  смена подписи) строка файла в MediaStore принадлежит прошлому владельцу, и
  `resolver.delete` бросает `RecoverableSecurityException` (Android 10+). Раньше
  это исключение всплывало из `saveBytesToDownloads` и срывало весь экспорт —
  теперь ошибка удаления только логируется, новая копия всё равно пишется и
  заменяет старую по имени.
- **Файл не появляется в Download при сбое нативного канала.** Тогда работает
  фолбэк через `path_provider` (`getDownloadsDirectory` →
  `getApplicationDocumentsDirectory`). Он покрыт `test/auto_export_test.dart`:
  каталог загрузок в тесте «недоступен», проверяется именно фолбэк.

## Будильники: инварианты срабатывания

Путь будильника: Dart `notification_service.scheduleAlarm` →
`AlarmSchedulerPlugin.scheduleAlarmClock` (setAlarmClock) → `AlarmReceiver`
(звонок через `AlarmForegroundService` + уведомление + экран задачи) →
`WakeTaskScreen` → `stopAlarmSound`. Догон после перезагрузки — `BootReceiver`
нативно из манифеста `alarm_manifest` (SharedPreferences, пишет плагин).

- **Срабатывание будильника НЕ зависит от уведомлений.** `scheduleAlarm`
  гейтит только по `_initialized`/`_supported`, но НЕ по тумблеру
  «Уведомления» и НЕ по `POST_NOTIFICATIONS`. Звонок поднимает
  `AlarmForegroundService` по точному `AlarmManager`, звук играет
  `MediaPlayer` сервиса — право на уведомления ему не нужно. Раньше жёсткий
  гейт `if (!_enabled || !await ensureNotificationPermission()) return false`
  молча запрещал постановку: стоило отказать в уведомлениях (или системе —
  снять право после обновления APK), как будильники оставались «включёнными,
  но не звонящими». Право лишь ПРОСИМ, но не требуем.
- **Одноразовый будильник не воскресает.** При срабатывании `AlarmReceiver`
  зовёт `AlarmSchedulerPlugin.markOneShotFired` + `removeManifestEntryFor`,
  а Dart на старте/возврате из фона гасит такие будильники через
  `AlarmService.disarmFiredOneShots` (канал `consumeFiredOneShots` — читается
  и очищается ровно один раз). Без этого «поставить один раз» превращалось
  в «звонит каждый день»: и Dart-перепланировка, и `BootReceiver` считали
  отзвонивший будильник «ещё не наступившим» и взводили его на завтра.
  Тот же инвариант в запасном пути плагина: `matchDateTimeComponents` =
  `null` при пустых `repeatDays` (раньше был `DateTimeComponents.time` —
  ежедневный повтор).
- **Prefs будильников переезжают при ребрендинге.** `PREFS_NAME` менялся
  `keramika_schedule` → `agysha_schedule` без миграции, и после обновления
  APK `MY_PACKAGE_REPLACED` будил `BootReceiver`, который читал ПУСТОЙ
  манифест и не взводил ни одного будильника («поставил на утро, обновилось
  ночью, утром тишина»). `AlarmSchedulerPlugin.migrateLegacyPrefs` переносит
  манифест и `fired_one_shots` из legacy-prefs; зовётся и в
  `registerWith` (Dart-путь), и в `BootReceiver.rescheduleFromManifest` —
  ДО чтения манифеста. Идемпотентно. Не переименовывать prefs без миграции.
- **Один звонок за раз.** `AlarmForegroundService.onStartCommand` при уже
  идущем звонке обязан сперва погасить прошлый звук (`resetAudio`): прежний
  `MediaPlayer` терял ссылку и продолжал играть рядом с новым — два звонка
  накладывались, «будильник двоит». Сброс вибрации идёт тем же экземпляром
  (`cancelVibration`, `VibratorManager.defaultVibrator`), что и старт.
- **Двойной показ экрана задачи гасится флагом** `_wakeScreenShowing`:
  cold-start (`_AlarmBootHost` как домашний экран) и hot (`onNewAlarmPayload`
  → `_handleNotificationTap`) не должны открыть `WakeTaskScreen` дважды.
- **Двойное закрытие гасится `_finished`** в `WakeTaskScreen._finish`:
  авто-закрытие (1 с после решения) и ручной «Выключить» идут одновременно —
  второй `pop`/`stopAlarmSound` ронял экран.
- **Перепланировка на старте/возврате** (`rescheduleAllNotifications`)
  сперва гасит прозвеневшие одноразовые, потом взводит включённые.
- **Каналы — не `late final`.** Раньше `_alarmPayloadChannel` и
  `_lifecycleChannel` присваивались в `initChannels()`, которую никто не
  вызывал: первый же `setMethodCallHandler` в `_startApp()` падал с
  `LateInitializationError`, и тап по уведомлению в ЖИВОМ приложении
  (`onNewIntent` → `onNewAlarmPayload`) не открывал экран задачи. Каналы
  создаются сразу константами, а `_listenForAlarmPayloads()` зовётся при
  монтировании `AgyshaAppState`. `MethodChannel` на web безвреден — не
  трогает платформу до первого `invoke`.
- **Затухание звонка — параллельно, а не после Dart-паузы.** `_finish` зовёт
  `stopAlarmSound` СРАЗУ (нативный `fadeOutAndStop` — 12 шагов по 25 мс), а
  не после 200-мс затухания плеера предпросмотра: иначе реальный будильник
  ещё 200 мс звучал на полной громкости.
- **Остановка звонка — адресная.** Удаление/выключение звенящего будильника
  не гасило звук: отмена `AlarmManager` и уведомления не трогают
  `AlarmForegroundService`, и он играл до 5-минутного `MAX_RING_MS`. Теперь
  сервис помнит `ringingCode` (= `alarm_id.hashCode`), а `stopFor(ringCode)`
  (канал `stopAlarmSoundFor`) глушит звук ТОЛЬКО если звонит именно этот
  будильник — иначе параллельный звонок другого будильника не срывается.
- Диагностика — чёрный ящик `alarm_fire_log.txt` (пишут и `AlarmLog.kt`, и
  `AlarmBlackBox`), читается через adb без root.

## Витрина и «Что нового»

- **Скриншоты для каталогов генерируются тестом**, не снимаются руками:
  `flutter test tool/screenshots/render_screenshots.dart` кладёт PNG в
  `fastlane/metadata/android/en-US/images/phoneScreenshots/`. В README снимков
  нет. Скрипт монтирует РЕАЛЬНЫЕ экраны в ТОЧНОЙ теме
  приложения по умолчанию (светлая лавандовая `ColorScheme.light`, не
  `fromSeed` — `fromSeed` даёт другую палитру, витрина расходится с видом).
  Шрифт с кириллицей (Roboto из pub-кэша / DejaVu) подгружается вручную,
  иначе `flutter_test` рисует «квадратики». Файл вне `test/`, поэтому
  обычный `flutter test` его не подхватывает.
- **Экран «Что нового» живой** (`changelog_screen.dart`): список берётся из
  публичных GitHub-релизов через `UpdateService.fetchChangelog()`, а не из
  захардкоженного массива (тот застрял на 1.6.72 при версии 1.6.104).
  Парсер `parseReleaseNotes` срезает таблицу SHA, заголовки, `by @… in …`,
  markdown-акценты, технический хвост в скобках, префикс conventional-commit
  (`feat:`, `fix(scope):`) и хвостовую пунктуацию, а также отбрасывает
  служебные коммиты (`release:`, `Merge`, `ci:`, `chore:`, `test:` …) и
  дубликаты — «Что нового» читается как заметки, а не как сырой `git log`.
  Важен ПОРЯДОК: служебные типы отсеиваются ДО снятия префикса, иначе от
  `ci:`/`chore(deps):` остаётся полезно выглядящий текст.
  ТРИ источника по очереди, потому что одного API мало: анонимный
  `api.github.com` даёт 60 запросов в час на IP, а мобильный оператор делит
  один IP на тысячи телефонов — отсюда регулярные 403 и «умерший» журнал.
  Порядок: API → Atom-лента `github.com/<owner>/<repo>/releases.atom`
  (последние 10 релизов, без лимитов; тело HTML разбирает `parseAtomFeed`) →
  последний удачный список из prefs (`changelog_cache_v1`). Если не ответил
  никто, экран показывает честное «Нет связи с GitHub» с кнопкой «Повторить»,
  а НЕ встроенный список версий 1.6.70–1.6.72: старые выпуски под видом
  свежих и читались как поломка. Покрывают `test/changelog_atom_test.dart`
  (Atom, кэш), `test/changelog_screen_test.dart` (офлайн-экран) и
  `test/services_test.dart` (парсеры).
- **Числа в README/docs не правятся руками.** Их считает
  `tool/docs_sync.py`: тесты — объявления `test(`/`testWidgets(`, файлы — по
  каталогам `test`, `lib/screens`, `lib/services`, `lib/widgets`, версия
  Flutter — из `ci.yml`, версия приложения — из `pubspec.yaml`. В CI job
  `docs` гоняет `--check` и падает при расхождении; обновлять —
  `python3 tool/docs_sync.py --write`. Расходились уже трижды
  (199→234→245→424 тестов, 33→39→42→75 файла, 49→56→65 компонентов), поэтому
  проверка машинная, а не «не забыть».
  Цифры: тестов объявлено 1175, файлов тестов 222, файлов в lib/screens 55, в lib/services 60, в lib/widgets 88.

- **Два списка изменений, один экран.** `ChangelogScreen(detailed:)`:
  `false` (настройки, «Что нового» для обычного человека) прогоняет релизы
  через `digestChangelog()` из `lib/services/changelog_digest.dart` — до 3
  пунктов на релиз, до 30 релизов, служебные пункты (рефакторинг, тесты,
  линт, CI, форматирование, «прибрался») отсеиваются списком префиксов,
  дубли схлопываются, релиз без полезных пунктов не показывается; `true`
  (уголок разработчика) показывает всё как есть, с счётчиком пунктов.
  Фильтр — чистая функция, поэтому покрыт `test/changelog_digest_test.dart`
  без виджетов. Новый служебный префикс добавляем в `_isTechnicalNote`.

## Эксклюзивная тема «IT-шник»

- Ключ темы `'itshnik'` (`ItshnikPalette.key`), **включается отдельной
  кнопкой** в карточке оформления настроек
  (`settings_itshnik_button.dart`), а НЕ каморой барабана: пока тема
  включена, барабан заменён заглушкой-пояснением. Причина —
  `_indexOfKey()` в `settings_theme_carousel.dart` возвращает 0 для
  незнакомого ключа, и барабан «выбрал» бы первую камору.
- Плитки помнят, откуда пришли: pref `theme_before_<ключ темы>`
  (`SettingsService.loadThemeBeforeExclusive/saveThemeBeforeExclusive`), и
  выключение возвращает прежнюю тему, а не системную. Ключ у каждой
  эксклюзивной темы свой: переключение IT-шник → Резидент не должно
  возвращать в IT-шник. Список «эксклюзивов» — `SettingsService.exclusiveThemeKeys`.
- **Фон лежит ПОД интерфейсом.** `ItshnikBackdrop` — самый нижний слой
  стека в `main.dart`, а `scaffoldBackgroundColor` у темы прозрачный:
  иначе непрозрачный градиент/сетка закрыли бы весь UI (реальный баг при
  первом заходе). Не переносить фон в `AnimatedSwitcher` верхних слоёв —
  там живут только полупрозрачные пятна/сияния других тем.
- Шрифты: `ItsPixel` (Pixelify Sans) — интерфейс, `ItsDigits` (Handjet) —
  цифры и служебные подписи. Оба SIL OFL 1.1 с кириллицей, лежат в
  `assets/fonts/` вместе с текстами лицензий; VT323 не годится — без
  кириллицы. Постобработка темы — `applyItshnikTheme(base)` в
  `lib/theme/itshnik_theme.dart`, отклик нажатия — `ItshnikSplash`.

## Эксклюзивная тема «Резидент» (Resident Evil + Ада Вонг)

- Ключ `'resident'` (`ResidentPalette.key`), палитра и постобработка —
  `lib/theme/resident_theme.dart` (`blood`, `brass`, `steel`, `ink`,
  `applyResidentTheme`, `ResidentSplash`). Экраны прозрачные: фон
  `ResidentBackdrop` (`lib/widgets/resident_overlay.dart`) — нижний слой
  стека в `main.dart`, как у IT-шника; отклик нажатий —
  `ResidentTapEffects` (`lib/widgets/resident_tap_effects.dart`).
- **Обе эксклюзивные плитки — ОДНА строка.** `ExclusiveThemesRow`
  (`lib/widgets/exclusive_theme_tiles.dart`) кладёт два равных
  прямоугольника в `Row`, высота по умолчанию 104; отдельные плитки на
  всю ширину больше не добавлять — владелец просил не занимать два ряда.
  Активная плитка помечена `Semantics(selected: true)`.
- `applyResidentTheme` вызывается из `buildAgyshaTheme` по `themeKey`,
  `ThemeMode` — всегда тёмный. Новую эксклюзивную тему заводить теми же
  тремя файлами (палитра / фон / эффекты) + ветка в `settings_service.dart`
  и `exclusiveThemeKeys`.

## Токены дизайна и движение

- `lib/utils/design_tokens.dart` — единый источник правды (`Radii`,
  `Spacing`, `Motion`, `Weights`). Тема (`lib/theme/app_theme.dart`) тянет
  из него радиусы и начертания. Правило: новое значение берём из шкалы,
  а не «ещё один магический радиус/длительность».
- `lib/utils/motion_prefs.dart` — `MotionPrefs.shouldReduceMotion` (системный
  запрос + тумблер в настройках). Декоративные БЕСКОНЕЧНЫЕ петли обязаны
  уважать его: `MotionAwareRepeat.ambientRepeat(...)` или явная проверка
  перед `repeat()` (как в `splash_screen.dart`). ФУНКЦИОНАЛЬНЫЕ индикаторы
  (точки «печатает…», крутилка прогресса) НЕ гасим — они несут состояние.
- Тумблеры вибрации и «убрать анимации» уже в настройках
  (`settings_screen.dart`), рядом кнопка «Очистить кэш» того же вида.
- **Фирменные FAB — по рецептуре главной таблетки.** Кнопки «+» и Ада
  (`OrganicFab`/`GlassFabTile` в `press_splat.dart`, `_buildFab` в
  `ai_guide.dart`) берут ТУ ЖЕ плоскую нейтральную поверхность, тонкую
  кромку `outlineVariant` и мягкую тень, что `_GlassCapsule` в
  `section_pill.dart`. Никакого цветного `primaryContainer`-градиента,
  primary-ореола и стеклянного блика: они делали FAB отдельным «стеклянным»
  островом. Значок Ады НА КНОПКЕ — монхромный (`AdaAvatar.monochrome`):
  тот же нейтральный медальон и `primary`-чернила, что у невыбранного
  значка таблетки; в чате/пузырях Ада остаётся цветной. Меняешь материал
  капсулы — правь и плитку, иначе семья распадётся.

## Круг 21: профиль, клавиатура, окно события, «Метель», статистика, питание

- **`PressScale.pressedOpacity`.** Крупной карточке мало масштаба: на плашке
  во всю ширину 1–2 % уменьшения почти не видно. Добавлен опциональный
  `pressedOpacity` (по умолчанию 1.0) — он гаснет тем же прогрессом, что и
  масштаб, поэтому лишних слоёв не появляется, а отклик читается. В профиле
  все `_Card` обёрнуты в `PressScale(0.99, pressedOpacity: 0.94)`; карточка
  музыки исключена (`pressable: false`) — внутри свои жесты (свайп/драг).
- **Своей клавиатуры в приложении больше нет.** `InlineKeyboard`
  (`lib/widgets/inline_keyboard.dart`) удалён по требованию владельца: и в
  листах профиля, и в чате Ады ввод идёт системной клавиатурой Android.
  Листы добавляют `isScrollControlled: true` и паддинг
  `MediaQuery.viewInsetsOf(context).bottom`, содержимое — в
  `SingleChildScrollView`. В «Добавить друга» «Добавить» — отдельная широкая
  кнопка под полями.
- **Плавный регистр клавиатуры.** `_CaseGlyph` держит оба начертания в одном
  слоте и переключает их кроссфейдом со сдвигом ±5 px по общему
  `_caseAnim` (240 мс). Подменять `label` кадром нельзя — владелец видит
  «буквы дёргаются».
- **Каскад шапок в окне ивента нельзя пускать одновременно с входом.**
  Волна слотов (0→12) поверх ещё «доезжающего» содержимого читается
  дёрганьем. `_seedHatsAfterEntrance` ждёт, пока `_open` пройдёт 60 %, и
  только тогда сеет. Плюс вход удлинён до 700 мс, а старт масштаба поднят с
  0.94 до 0.975 — 6 % на крупной карточке выглядели «наездом».
- **Снежинки «Метели» — круги, не штрихи.** `drawLine` читался царапинами,
  а тёмный `0xFF5C7C8C` — мусором. Теперь светлое ядро `0xFFF4FBFF` плюс
  широкий белый ореол. Сияние приглушено (alpha 0.11/0.13/0.12).
- **«Иероглиф» в статистике — это наложение.** `AnimatedSwitcher` с
  `FadeTransition` держит оба ребёнка в дереве во время кроссфейда: старый и
  новый процент рисовались друг поверх друга в одной точке. Убран — числа
  меняются мгновенно (они и так не кадровые). Вторая причина — точка
  «сегодня» (`chartBottom + 6`) лезла ровно под подпись последнего дня;
  удалена, последний столбик и так подсвечен колонкой.
- **Лаг графика — клип-слои.** `canvas.clipRRect` на каждый из 30 столбиков
  = 30 слоёв отсечения на кадр роста. Стек рисуется без клипа: нижний
  сегмент прямоугольником, верхний — `RRect` со скруглённой верхней кромкой.
- **Питание: геометрия свайпа.** Радиус карточки и красной плашки выровнены
  по 20 — как у привычек и задач. Заголовок дня («Сегодня») теперь
  `_DayHeader`: новый раскрывается по высоте, ушедший остаётся «призраком»
  (`_dayGhosts`) и гаснет. Значок закрепа без `easeOutBack` — мягкий разгон.

## Частота экрана: 60 Гц по умолчанию

- Замер на эталоне (Realme 14 5G, Mali-G57) при 120 Гц: растровка
  **7.5 мс в среднем, p90 11.1, макс 113**, тормознуло 29 % кадров. 120-герцовому
  кадру нужно 8.3 мс — сцена в это не укладывается физически, и телефон
  показывает рваные 90–100 fps. 60-герцовый режим удваивает бюджет (16.6 мс),
  и те же кадры проходят целиком; вид и длительности анимаций не меняются.
- Поэтому `DisplayMode.configure(...)` вызывается со старта ДО первого кадра
  (`main.dart`) и просит 60 Гц всегда, если человек не включил «Разрешить
  высокую частоту экрана» в уголке разработчика (pref `allow_high_refresh`,
  `SettingsService.readAllowHighRefresh`). «Оптимизация» (`PerfPrefs`) держит
  60 Гц принудительно и через ту же точку — второй ветки «переключить режим»
  в коде быть не должно. Смена режима — это перерисовка панели, поэтому
  `configure` не дёргает платформу, если итог не изменился.
- Канал `com.wetcorp.agysha/display` реализован в `MainActivity.kt`:
  `setRefreshCap` (режим окна), `displayState` (фактические числа).
  **Выбор режима — «60 Гц и не ниже»** (`pickSixty`): `minByOrNull { abs(rate -
  60) }` на панели с режимами 120/90/48 выбирал 48 Гц, кадр 20.8 мс вместо
  16.6 — экран читался хуже прежних рваных 90, а панель показывала «экран:
  120 Гц, тормознуло 45 %». Порядок: точные 60 (±0.6) → ближайший СТАРШИЙ →
  самый быстрый из имеющихся. Дополнительно ставится устаревший
  `preferredRefreshRate` — Realme UI слушает именно его, а `modeId` может
  проигнорировать. Запрос повторяется при возврате из фона (`reapply`).
- **Частоту окна спрашиваем у платформы, а не у Dart.** `Displays.refreshRate`
  на адаптивных панелях отдаёт НОМИНАЛ (120), даже когда окно ограничено 60:
  бюджет кадра считался 8.3 мс, и панель объявляла тормозами нормальные кадры
  60-герцового режима. `DisplayMode.readState()` берёт `Display.getMode()`
  (фактический режим) и `supportedModes` (номинал); `JankProbe.budgetMs`
  считается по режиму окна в момент чтения — кэш оставлял на экране бюджет
  старта рядом с темпом 20 мс, и числа противоречили друг другу.
- **A/B движка.** `release.yml` принимает `impeller: 'false'` (ship.yml
  пробрасывает одноимённый choice, dry_run соберёт APK без релиза):
  `AGYSHA_IMPELLER` уходит в плейсхолдер манифеста. Тот же версия/подпись —
  Skia-APK встаёт поверх Impeller-сборки, и панель «Плавность» даёт сравнение
  растровки на одном телефоне.

## Движок отрисовки: Impeller по умолчанию

- Манифест берёт значение из плейсхолдера `enableImpeller`
  (`android/app/build.gradle.kts`), **по умолчанию `true` — Impeller**. Флаг
  `AGYSHA_IMPELLER=false` (env или `-PenableImpeller=false`) собирает на Skia;
  CI-вход `impeller` у `ship.yml`/`release.yml` делает то же в сборке.
- **Skia на Mali-G57 проверена и оказалась ХУЖЕ.** Владелец поставил A/B APK на
  том же коде: на Skia подтормаживания жёстче. Значит 11–13 мс растровки при
  2 мс сборки — это не цена мультисэмплинга Impeller, а стоимость самой сцены
  (слои, скруглённые клипы, тени). Сменой движка это не лечится — не предлагать
  её снова как «обход».
- Приложение само называет движок: `displayState` отдаёт `impeller` из
  метаданных манифеста, панель «Плавность» печатает «Движок: Impeller · тема …».
  Не вычислять движок константой — A/B-сборка отличается только манифестом.
- Флаг `--enable-impeller` у `flutter build` помечен в движке как deprecated;
  источник правды — плейсхолдер манифеста.

## Кадры в простое: часы декора гаснут сами

- `_DecorClock` (`lib/utils/ambient_loop.dart`) — единственный источник кадров,
  когда человек ничего не делает: декоративные петли спят, а часы просят кадр
  на каждом vsync. На слабом GPU каждый такой кадр — полная сборка сцены
  (замер: 11 мс), поэтому «просто открытое приложение» греет телефон и держит
  ~58 fps вместо 60.
- Теперь часы **гаснут через 3 секунды без касаний** (`_idleAfter`): движок
  перестаёт просить кадры совсем. Корневой `Listener` в `main.dart` зовёт
  `pokeDecorClock()` на `onPointerDown`/`onPointerMove`, и движение
  возвращается на первом же касании. Логику не переносить в таймеры петель:
  гасить надо ИМЕННО общие часы, иначе тикер продолжает просить кадры.
- **Возврат из фона — тоже касание.** `MotionAwareRepeat` держит маленький
  `WidgetsBindingObserver`: на `paused`/`hidden` останавливает контроллеры, на
  `resumed` запускает их с ТЕКУЩЕГО значения и зовёт `pokeDecorClock()`.
  Без этого после сворачивания часы считали себя простаивающими, а старый
  `Ticker` на возврате догонял пропущенное время — декор «замирал» или фаза
  прыгала вперёд. `setFrozen(false)` тоже сбрасывает `_lastInput`: включение
  тумблера само по себе означает «движение снова нужно».
- `_arm()` не запускает тикер при пустом списке спящих: `poke` приходит на
  каждое касание, и без этой проверки тикер переживал снос дерева
  («an animation is still running even after the widget tree was disposed»).
- Тумблер «Фон и декор: остановить» в панели «Плавность»
  (`lib/utils/decor_prefs.dart`, ключ `decor_frozen`) гасит часы целиком —
  вечный фон замирает, кадров от декора нет вовсе. Применяется ДО первого
  кадра в `main()`. Это и аварийный тормоз для слабых телефонов, и способ
  проверить на устройстве, виноват ли декор.

## Карточка — кант, а не тень; отдача — заливка, а не клип

- `cardTheme` в `app_theme.dart`: `elevation: 0` и волосяной кант
  `outlineVariant`. Размытая тень `Card` — отдельный offscreen-проход на
  КАЖДУЮ видимую карточку в каждом кадре; на Mali-G57 список из восьми
  карточек стоил 17–25 мс растровки (замер владельца на прокрутке
  будильников). Эксклюзивные темы (IT-шник, Резидент, Cyber, Новый год) так
  и были сделаны — тень оставалась только у темы по умолчанию, то есть у
  большинства пользователей. Решение седьмого круга «карточки читаются
  тенью» этим отменено осознанно, тест `polish_round_seven_test.dart`
  переписан: тени нет, кант виден.
- `pressGloss` / `pressTint` (`press_scale.dart`) скругляют **саму заливку**
  (`BoxDecoration(borderRadius:)`), а не `ClipRRect` вокруг неё: клип — это
  маска на область карточки, и он висел в дереве у каждой нажимаемой
  карточки постоянно. Тон нажатия теперь `DecoratedBox` (не `ColoredBox`) —
  тесты `press_tint_*_test.dart` читают альфу из `BoxDecoration.color`.
- Если рамка/тень всё же нужна — волосяной `BorderSide` или ровный круг
  малой плотности. `blurRadius` на крупной плашке в списке не возвращать.

## Корневой `ClipRRect` убран

- Раньше всё приложение было обёрнуто в `ClipRRect(borderRadius: 22)` ради
  скруглённых краёв при оттягивании. Это маска на ВЕСЬ кадр: движок применяет
  её при каждой перерисовке, и на слабом GPU она стоит несколько миллисекунд
  сама по себе. Физический экран телефона и так скруглён, поэтому маску
  убрали. Не возвращать «для красоты»: цена платится в каждом кадре.

## Плавность: грабли, на которые уже наступали

- **Содержимое разделов меняется одним фейдом.** Привычки задают образец:
  `AnimatedSwitcher` 320 мс, `easeOutCubic`/`easeInCubic`, только
  `FadeTransition`, ключ на ПРЯМОМ ребёнке (`list`/`empty`). Задачи раньше
  подменяли список/пустое состояние кадром; проверки имели свой
  `_SectionReveal` (слайд поверх слайда PageView), теперь все четыре раздела
  идут одинаково. Регресс — `test/section_content_fade_test.dart`.
- **Формы не перечитывают уже загруженные сервисы.** `AddTaskScreen` звал
  `TaskService.load()` в `initState`, и его `notifyListeners` приходил после
  открытия окна — контент «доезжал» отдельной волной, в отличие от привычки.
  Грузим только при `!isLoaded`; данные уже прочитаны в `main()`.
- **Все разделы строятся ДО перехода, а не в его середине.**
  `PageView` с `allowImplicitScrolling: true` кэширует ОДИН вьюпорт: раздел
  через два шага строился первый раз посреди доводки — замер 148 мс на
  кадре при 0.2 мс в остальных («жёсткий подлаг в конце доводки экранов»).
  Теперь `scrollCacheExtent: ScrollCacheExtent.viewport(4.0)`: четыре экрана
  строятся на старте (за сплэшем, +~100 мс в debug), переход — только
  движение готовых слоёв. Не возвращать дефолт «соседний вьюпорт».
- **Окна добавления открываются без каскада.** У привычки содержимое стоит
  вместе с окном; задачи, проверки и будильники догоняли его `StaggerIn`
  (fade + подъём, до 600 мс задержки). Каскад из этих окон убран — все четыре
  идут одним `SmoothKeyboardBody` + `ListView`. `StaggerIn` остаётся спискам
  и настройкам, где он разносит реально длинный контент. Регресс —
  `test/form_entrance_test.dart`.

- **`slideUpRoute` без масштаба всего экрана.** `ScaleTransition 0.97` на весь
  экран заставлял GPU перефильтровывать большой слой каждый кадр: длинные
  формы задачи/будильника открывались «подтормаживая», а текст в середине
  перехода мылился. Остались слайд + проявка. Регресс —
  `test/page_transitions_test.dart`.

- **`toImageSync` в кадре тапа — так не делать.** Синхронный
  `RenderRepaintBoundary.toImageSync` / `Picture.toImageSync` строит сцену и
  копирует кадр прямо на UI-потоке: в момент нажатия это читается как рывок
  и просадка всего приложения. Снимок для размытия окна выхода берётся
  АСИНХРОННО (`toImage`) и ЗАРАНЕЕ — кнопка «Выйти» греет растр на
  касание/наведение (`_prewarmExitBackdrop`), сам тап лишь забирает готовый.
  Вторая половина грабли: `dispose()` исходного `ui.Image`/`ui.Picture`
  ДО завершения растеризации роняет кадр при отрисовке («Cannot clone a
  disposed image») — фон мигал. Освобождать только ПОСЛЕ `await`.
- **`RepaintBoundary` — СНАРУЖИ `Transform`, не внутри.** Внутри поворота
  карточка превращалась в готовую текстуру, и перспективная матрица каждый
  кадр её сэмплировала: шрифт под наклоном покрывался полосами и «пикселил».
  Теперь граница стоит выше `Transform` (в `PressScale`, в странице «куба»
  артефактов), поэтому карточка перерисовывается чётко, а соседи списка всё
  равно не перерисовываются. Регресс — `test/press_tilt_raster_test.dart` и
  `test/gift_card_layer_test.dart` (границы внутри `Transform` быть не должно).
- **`IntrinsicHeight` на карточке списка — дорого.** Каждый такой виджет
  добавляет intrinsic-проход по всему поддереву на каждый layout; на списке
  из десятков карточек при скролле это «экран адски стопорится». В
  `habits_screen.dart` их было два на карточку (в `tasks`/`alarms` — ноль);
  центрирование делается `Row(crossAxisAlignment: center)`, а не intrinsic.
- **Layout текста в кадре анимации — лишняя работа.** Если строка не
  меняется, а меняется только эффект (шейдер блика, цвет, прогресс
  зачёркивания), держим `TextPainter` в кэше и переиспользуем; шейдер
  подставляем в `Paint` уже готового span (`_ShineTextPainter`,
  `AnimatedStrikeText._StrikeLayout`).
- **`ShaderMask`/`Opacity` на весь экран — это `saveLayer` каждый кадр.**
  Для затухания растровой картинки прозрачность задаёт сам `RawImage`
  (пишется прямо в `Paint` при отрисовке), отдельный слой не нужен.
- **`OverscrollNotification` не приходит с `BouncingScrollPhysics`.** У
  упругой физики пиксели уходят за границу свободно, и `applyBoundaryConditions`
  возвращает ноль — «перепротяжка» нигде не сообщается. Поэтому растяжение
  края (`_StretchScroll` в `stats_screen.dart`) считается НЕ по уведомлению, а
  по самой позиции: `minScrollExtent - pixels` / `pixels - maxScrollExtent`,
  которую опрашивает тикер, пока жест активен. Пружина возврата тогда сама
  тянет масштаб обратно, отдельная анимация отпускания не нужна. С
  `ClampingScrollPhysics` `OverscrollNotification` приходит — это разные
  механики, не путать.
- **Декоративный `Transform` нельзя вставлять/убирать под пальцем.** Если в
  покое возвращать `child` напрямую, а при протяжке оборачивать в
  `Transform.scale`, дерево меняется прямо во время жеста — и скролл рвётся
  (drag перестаёт двигать список). Держим `Transform` всегда, «покой» — это
  масштаб 1.0. Проверка в тесте — по ключу `ValueKey('stats_stretch')`.
- **`NotificationListener` обязан быть ВЫШЕ скролла.** Растяжение края ловит
  уведомления скролла, поэтому `_StretchScroll` оборачивает
  `SingleChildScrollView` СНАРУЖИ. Если положить слушателя внутрь скролла
  (обернуть `Column`-контент), уведомления до него не доходят и растяжение
  молча перестаёт работать — без единой ошибки.
- **Деформацию скролла надо сглаживать по времени, а не повторять замер.**
  Позиция при упругой протяжке дрожит от кадра к кадру; масштаб, повторяющий
  её в лоб, читался как лаги. Экспоненциальное сглаживание с шагом от
  реального `dt` (`k = 1 - exp(-dt * _smooth)`) даёт одинаковую плавность на
  60 и 120 Гц. У нуля «хвост» обрезаем, иначе значение сходится к нулю
  бесконечно и тикер не останавливается.
- **Верхняя плашка не должна растягиваться вместе с контентом.** Общая
  сводка (`stats_screen.dart`) едет отдельным `header`-слотом вне
  `Transform.scale`: иначе при протяжке она «плывёт» под пальцем и читается
  как рывок.
- **Фон темы — самая дорогая вечная анимация.** Он идёт через
  `MotionPrefs.ambient` (общие часы декора), и на 60 fps фон «Метели»,
  «Резидента», «Cyber psychos» или «Нового года» перерисовывался КАЖДЫЙ кадр:
  растровка 11.5 мс на экране настроек, 80 % кадров мимо бюджета, при сборке
  1–2 мс. Теперь часы декора дают 30 fps (`FpsCapVsync(fps: 30)`): для
  медленного снега/лент разницы не видно, а стоит вдвое дешевле — кадры декора
  идут через один, и на «свободных» кадрах рисуется только контент. Прежний
  запрет на 30 fps держался на старом бюджете (он брался из фактического темпа
  кадров) — бюджет теперь из режима окна, ограничение снято.
- **Вечная декоративная анимация чисел — главный источник лага экрана.**
  «Глитч» цифр статистики (два бегущих цветных двойника-тени) перерисовывал
  текст каждый кадр и вдобавок читался «иероглифом» на мелком числе. Числа
  сделаны статичными: свечение — одна мягкая `Shadow`, ноль лишних кадров.
  Не возвращайте `AnimationController.repeat()` под цифры.
- **Даже статичная тень на мелком числе — «иероглиф».** Мягкая `Shadow` под
  числом 10–12 px читается мутной кляксой на светлом фоне. Числа статистики
  (`_StatNumber`) — ЧИСТЫЙ текст, без `shadows` вовсе. Проверка в
  `polish_round_twenty_test.dart`.
- **`MaskFilter.blur` в `CustomPainter` — скрытый лаг.** Ореол «лучшего дня»
  на графике рисовался размытым кругом: размытие пересчитывалось КАЖДЫЙ кадр
  роста столбиков и на слабом GPU заметно тормозило. Замена — ровный круг
  малой плотности (`alpha: 0.10`), без блюра: глаз разницы не видит, кадр
  дешевле.
- **Кисти в `paint()` — до цикла по столбикам.** Тридцать `Paint()..color`
  на кадр (по штуке на столбик) — лишний мусор для GC и растеризатора.
  Все кисти (`habitPaint`, `taskPaint`, `outlinePaint`, `emptyDot`) собираются
  ОДИН раз перед циклом.
- **Подписи в `CustomPainter` не касаются кромки холста.** Дата «1»/«30»,
  прижатая к краю, сливалась с первым/последним столбиком и читалась
  «иероглифом». Отступ 3 px (`const inset = 3.0`) и кегль 11/w700 вместо
  10/w600 — цифра читается сразу.
- **Акцент внутри окна ивента — алая семья, а не `cs.primary`.** На
  дефолтной палитре primary сиреневый, в «Метели» — бирюзовый: медальон,
  бейдж дня, полоса прогресса и значок подарка читались чужими вставками
  внутри кровавой карточки. Один `accent = Color.lerp(BrandColors.red,
  cs.primary, 0.10)` на всю карточку, полоса — без примеси `tertiary`
  (в «Метели» он фиолетовый), кнопка «Забрать» — `lerp(..., 0.08)`.
- **Скелетон загрузки не крутит `CircularProgressIndicator`.** Штатный
  индикатор перерисовывается каждый кадр, пока идёт чтение, и вход окна
  ивента читался «дёрганым». Заглушка — разовый `TweenAnimationBuilder`
  (короткая пульсация) и дальше ноль кадров.
- **«Метель» — фон, а не сцена.** Шесть полос (четырнадцать заливок на кадр)
  и тридцать четыре снежинки читались на экране цветной кашей поверх
  контента. Теперь три полосы (одна подсветка неба + две ленты по два
  сегмента, пять шейдеров) и двадцать две неброские снежинки: небо держит
  настроение, но текст и карточки остаются читаемыми.
- **Смена аватарки анимируется, только если ключ стоит на ПРЯМОМ ребёнке
  `AnimatedSwitcher`.** В `ProfileAvatar._inner` ключ лежал на `SizedBox`
  ВНУТРИ `AnimatedBuilder`, а сам билдер был без ключа: переключатель видел
  «тот же виджет» и менял аватарку мгновенно. При этом содержимое обязано
  строиться ВНУТРИ билдера — иначе `sigma` размытия, растущая от прокрутки,
  замерзает на значении последней пересборки родителя.
- **Параллакс аватарки не нужен: он даёт «залысину».** Сдвиг содержимого
  круга вверх при прокрутке открывал сверху пустую полосу. Оставлено только
  размытие (`ProfileAvatar.motion` без `Transform.translate`). Тест-регресс —
  в `test/polish_round_two_test.dart` (ищет отсутствие `ValueKey('avatar_motion')`).
- **Размытие — НАСТОЯЩИЙ кросс-фейд, а не копия поверх.** Размытый слой
  ложился ПОВЕРХ резкого, и резкая картинка «съедала» расфокус — он читался
  слабым. Теперь резкий слой гаснет (`1 - amount`), размытый проявляется.
  Оба слоя под `RepaintBoundary`: сигма постоянна, при прокрутке меняется
  только прозрачность, растры берутся из кэша.
- **Обводка карточки статистики — ОДНА.** `_ringedCard` рисует градиентное
  кольцо; `Card` внутри с ненулевым `elevation` добавлял ВТОРОЙ край, и кант
  читался жирным. У карточек статистики `elevation: 0`; внутренние канты
  мотивационной карточки — волосяные (0.6–0.8).
- **Лист с встроенной клавиатурой — под `RepaintBoundary`.** Листы профиля
  («Добавить друга», «Очки», действия над другом) изолированы: перерисовка
  клавиатуры не тянет весь экран. Строки действий («Очки»/«Удалить») обязаны
  иметь отдачу (`PressScale`) — раньше тап срабатывал без отклика.
- **Смена шага листа (действия → очки) — сразу, плавность несёт переход.**
  Искусственная пауза перед сменой контента (`Future.delayed` в `_pressThen`)
  только добавляла лаг между пальцем и откликом. Плавность даёт сам
  `AnimatedSwitcher` (`SlideTransition` + fade на `Motion.emphasized` —
  нулевая скорость на обоих концах) плюс `AnimatedSize` вокруг.
- **`BackdropFilter` под анимацией появления/ухода «мигает».** Размытие
  пересобирается каждый кадр, пока идёт transition, и окно/плашка мерцает.
  В окне подтверждения обновления (`_UpdateConfirmDialog`) и в снекбаре
  стекло делается БЕЗ размытия: полупрозрачная подложка
  (`surfaceContainerHigh`/`primaryContainer`, alpha ≈ 0.9/0.78) — тот же вид,
  но без пересборки фильтра. Прозрачность даёт «стекло», плавность — чистая
  отрисовка.
- **Таблетка-бейдж с градиентным кольцом: закладывай толщину кольца в
  размер.** Кольцо — внешний `Container` с `padding: 1`; если ширину/высоту
  считать только по контенту, содержимое сжимается на 2 px. Размер
  прибавляем на двойную толщину канта.
- **Кант окна обновления — ПОЛУПРОЗРАЧНЫЙ КРАСНЫЙ бренда, как у клавиатуры.**
  Градиент `primary → tertiary` на дефолтной палитре уходил в сиреневый и
  выбивал окно из «кровавой» семьи. Теперь кромка — один алый тон
  (`BrandColors.red`, alpha 0.22…0.55 по периметру), а подложка — красный
  отлив через `Color.alphaBlend`, как у прочих «стеклянных» плашек.
- **Фирменный алый — один источник: `BrandColors.red` в `design_tokens.dart`.**
  До этого `0xFFE0192F` был скопирован в трёх файлах (клавиатура, пятна FAB,
  кольцо музыки) — правка тона требовала синхронных изменений. Все они теперь
  ссылаются на константу.
- **Значок Agysha «зайчик» — СВОЙ векторный глиф, а не шрифтовая иконка.**
  `lib/widgets/agysha_bunny.dart`: силуэт описан нормированно (0…1) и потому
  чётко ложится и на 18 px таблетки, и на 22 px медальона окна. Системные
  `Icons.system_update_alt`/`Icons.cruelty_free` читались чужеродно, а стрелка
  в мелком размере сливалась в пятно. Общий глиф для таблетки и окна — одна
  рецептура, а не две похожие картинки.
- **Живой зайчик — `AnimatedBunny`, а не покадровая перерисовка.** Глиф
  [AgyshaBunny] рисуется ОДИН раз в постоянный слой (`RepaintBoundary`), а
  кадры анимации лишь переносят готовый растр: `Transform.translate` (подскок)
  и `Transform.scale` (лёгкое растяжение на отрыве / сплющивание на посадке).
  Кривые за кадр не пересобираются — именно на этом раньше «лагало» вечное
  «дыхание». Цикл — `sin(π·x)` внутри фазы подскока: значение И производная
  нулевые на обоих концах, стык витков без рывка; фаза покоя даёт мягкое
  «дыхание». Подскок регистрируется через `ambientRepeat` (миксин
  `MotionAwareRepeat`) и гаснет на «убрать анимации».
- **Вход значка уважает «убрать анимации» НЕ пропуском, а завершённым
  контроллером.** `_enter` создаётся с `value: MotionPrefs.shouldReduceMotion ?
  1 : 0`: при выключенном движении `_enter.forward()` не вызывается, и если
  оставить контроллер на нуле, зайчик остаётся полностью прозрачным. Проверено
  виджет-тестом «при «убрать анимации» зайчик остаётся видимым».
- **На фирменных FAB (плюс и Ада) пятен нет.** `BloodSpecks`/`BloodSpeckPainter`
  из `press_splat.dart` удалены по требованию владельца: плитка должна быть
  чистой, как главная таблетка разделов. Отдельный `lib/widgets/blood_speck.dart`
  (`BloodSpeck`, единственное число) — это оформление карточки привычки и
  капсулы будильника, его не трогать.
- **Кольцо музыки: ОДИН шейдер на кадр.** Три `createShader` за кадр
  (свечение + линия) читались лагом пульса на слабом GPU. Теперь градиент
  строится один раз, а прозрачность слоёв даёт `ColorFilter.modulate`.
  На паузе пульс не обрывается кадром: `Timer(_fade)` даёт гаснущему кольцу
  дожить фейд, и только потом `_ctrl.stop()`.
- **Очки рейтинга меняются ПО БУКВАМ, как поле очков.** `SmoothDigits`
  (`lib/widgets/smooth_digits.dart`) оборачивает `SmoothTyping`: цифра
  проявляется из прозрачного, старая гаснет. Барабан `AnimatedCounter`
  читался грубым подменом. `sample` держит ширину — при «99 → 100» строка
  не дёргается по горизонтали.
- **`MaskFilter.blur` на Impeller размывает ПРЯМОУГОЛЬНИК слоя.** Круглая
  обводка со свечением через `MaskFilter.blur` давала вокруг кольца
  светящуюся КВАДРАТНУЮ кромку (видно на устройстве, в software-рендере
  теста — чисто). Мягкость делаем второй, более широкой полупрозрачной
  обводкой (`strokeWidth = stroke * 3.2`), без `MaskFilter`. Тест-регресс —
  `test/polish_round_fourteen_test.dart` (углы окна без цвета, кромка цветная).
- **Кольцо со свечением — отступ на ПОЛНУЮ ширину свечения.** Радиус
  считаем `min(w,h)/2 - stroke * 1.6`, иначе широкая обводка выходит за окно
  виджета и её режет соседний клип.
- **Цвета долей столбчатого графика — из РАЗНЫХ ролей темы.** В Material
  You `secondary` почти сливается с `primary`: две доли столбика читались
  одним пятном («непонятно, что нарисовано»). Привычки — `primary`, задачи
  — `tertiary`; контур столбика — волосяной (`strokeWidth 0.5`), иначе
  частокол из 1 px линий выглядел жирным.
- **Полоса прогресса — ровная заливка, без тёмных краёв.** Градиент с
  затемнёнными концами читался грязным пятном и спорил с тонкой обводкой
  карточки; один тон акцента с еле заметным световым швом справа — монотонно
  и чисто.
- **Обводка карточек статистики — действительно волосяная.** `_hairline`
  снижен до 0.45 (было 0.6): на плотности 3× кант всё ещё виден, но уже не
  «толстый». Толстая (1.6) — только у сводки общего прогресса.
- **Отдача кнопок — не забывать на НОВЫХ экранах.** `PressScale` вокруг
  `FilledButton`/`OutlinedButton`/ячейки; окно пробуждения долго был
  единственным экраном без отдачи (палец нажимал — кнопка не двигалась).
- **`Matrix4.getMaxScaleOnAxis()` в тестах отдачи бесполезен.** У
  `Transform.scale` ось Z остаётся единичной, поэтому максимум ВСЕГДА 1.0 —
  проверка «кнопка уменьшилась» молча проходит на сломанном коде. Читать
  масштаб по X: `transform.entry(0, 0)` (см. `test/wake_task_press_test.dart`).
- **Анимацию отдачи проверять на середине, а не на конце.** `PressScale` в
  окне пробуждения вдавливается за 160 мс; `pump(200 мс)` дожидается конца
  анимации, и масштаб снова 1.0. Гнать кадры до половины длительности.
- **Наклон без projective-перспективы — иначе текст мылится.** `rotateX/
  rotateY` дают объём, но `setEntry(3, 2, …)` заставлял Impeller растрировать
  глифы под наклоном: буквы «плыли». Матрица оставлена аффинной, поэтому текст
  рисуется заново и остаётся чётким. Регресс — `test/polish_round_smoothness_test.dart`
  (m[3][2] = 0, а наклон читается).
- **Блик нажатия — `pressGloss(radius, strength:)` в `pressOverlay`.**
  Глянец рисуется ПОВЕРХ заливки и повторяет скругление самой кнопки;
  внутри `child` его рисовать нельзя — заливка `FilledButton` закроет слой.
- **Подложка нажатия набегает по `easeInOutCubic`.** Прежний smoothstep в
  квадрате разгонялся незаметно, а затем наливал фон рывком. Общая кривая
  живёт в `pressTintOverlay`/`PressTintBehind`/`pressGloss`; регресс —
  `test/press_tint_fade_test.dart` (первый кадр почти прозрачен, альфа растёт
  монотонно).
- **Свайп-удаление спрашивает одно и то же.** Все экраны зовут
  `showAgyshaDeleteConfirm` из `agysha_confirm_dialog.dart`: вопрос «Вы
  уверены, что хотите удалить?», ниже — название удаляемого и «Действие
  нельзя отменить.». Не собирать `body` из случайных полей (`name?`,
  `timeLabel`, `question`) на месте — так вопрос снова станет разным.
  Покрыто `test/delete_confirm_test.dart`.
- **«Оптимизация» не выключает 3D-наклон.** `PerfPrefs.active` в `PressScale`
  больше не гейт: наклон — отклик на палец и живёт только пока палец на
  элементе. Уважается лишь `MotionPrefs.shouldReduceMotion`.
- **`SmoothDigits` рисует число без `TextField`.** Раньше внутри лежало
  невидимое поле ввода ради совпадения метрик со шрифтом поля. Для ЧИСЛА это
  вредно: скрытое поле попадало в `find.byType(TextField)` и сдвигало выбор
  настоящих полей в тестах (питание: «калории» уезжали на другое поле, тест
  падал на `'0' != '500'`). Теперь разряды — обычные `Text` в `Row` с
  `AnimatedSwitcher` на каждый разряд; ключ считается ОТ ПРАВОГО края
  (`digit_<last - i>`), поэтому при «500 → 1500» анимируется только новый
  старший разряд.
- **Свечение кольца музыки — радиальное затухание, а не «слоёный бублик».**
  Одна широкая обводка (`strokeWidth = stroke * 3.2`) с `RadialGradient`
  (альфа 0 → пик на середине полосы → 0) даёт мягкие края без резкой
  окружности; `SweepGradient` задаёт перелив тона, оба шейдера строятся по
  разу за кадр. `MaskFilter` не возвращать (квадратная кромка на Impeller).
  Регресс — `test/polish_round_twelve_test.dart` / `_fourteen_test.dart` /
  `_sixteen_test.dart` (ровно 2 `createShader` и 2 `drawCircle`).
- **Переход «пусто ↔ история» не выбрасывает уходящего ребёнка.** Прежний
  `layoutBuilder: (c, p) => Stack(children: [?c])` ронял уходящего кадром, и
  подпись «Пока нет приёмов пищи» мигала. Держим уходящего ПОД текущим и
  схлопываем по высоте (`ClipRect` + `Align(heightFactor: animation.value)`),
  кривая ухода — `easeOutQuad` (гаснет быстрее, чем растут строки).
- **Комментарии-кракозябры («РјРµС…Р°РЅРёР·Рј») чинить, а не оставлять.**
  В `nutrition_screen.dart` при прошлых правках UTF-8-текст писался поверх
  cp1251-байтов: `вЂ”`, `В·`, целые фразы. Читается как «иероглиф» и путает
  следующий проход. Ловить так: строка содержит `Р`/`С` + кириллица подряд и
  декодируется в осмысленный русский через `latin1`/`cp1251`.
- **Кнопки в `AlertDialog` тоже несут `PressScale`.** Диалог удаления приёма
  пищи был единственным окном без отдачи — «Отмена»/«Удалить» не отвечали на
  палец.
- **Конец витка «Матрицы» — копия предыдущего, а не fade.** В
  `_MatrixRainPainter.paint` кроме текущей нити рисуется её копия на `span`
  выше, если она пересекает экран. На стыке 17-секундного витка новая нить
  входит сверху ровно тогда, когда старая уходит за нижнюю кромку: нет
  скачка «снизу наверх» и нет `saveLayer` на кадр. Копия рисуется только
  у кромки, поэтому оптимизация «два `drawParagraph` на колонку» остаётся.

- **`TypingText` — старый по-буквенный вид, но один `drawAtlas`.** Прежний
  вид (каждая буква гаснет/проявляется со сдвигом) сохранён, однако глифы
  больше не рисуются `TextPainter`-ами в каждом кадре: при раскладке они
  запекаются в ОДИН компактный атлас, а кадр — один `drawAtlas` с
  трансформами и цветом-альфой на спрайт. Атлас с 16 копиями уровней
  оказался тяжёлым; альфу даёт `BlendMode.modulate` с цветом спрайта.
  Источник спрайта включает 1 px поля, иначе первая/последняя буква
  обрезалась. `_TitleWithDot` кэширует `getBoxesForSelection`,
  `RepaintBoundary` изолирует слой. Регресс
  `test/typing_text_render_test.dart` проверяет, что прозрачность реально
  меняется, а не только `progress`.
- **Смена имени в шапке — ОДИН кружок онлайна.** Внешний `AnimatedSwitcher`
  держал два `_TitleWithDot` одновременно: во время кросс-фейда появлялись
  второй кружок и вторая дорожка — это читалось мусором. Теперь текст
  переключается внутри заголовка, а кружок и хвостик одни и плавно едут к
  новой букве (`TweenAnimationBuilder` по `_TitleMetrics`).
- **`pressTintOverlay`/`pressGloss` не подменяют слой на `SizedBox` при
  `progress == 0`.** Подмена в первом/последнем кадре давала короткое
  мигание фона; слой живёт всегда, при нуле у него просто alpha 0.
- **`NoiseMaskTile(embedded: true)` внутри `devWavyTile`.** Вложенный
  `PressScale` давал двойной 3D-наклон и мигающую синюю подложку; отдачу и
  наклон ведёт только наружная плашка.
- **Меню отладки — карточки под `PressScale`.** Голый `Card` с `InkWell`
  срабатывал, но не отвечал наклоном; кнопка «Назад» — общий
  `BackButtonTooltip` с круглой подкраской нажатия.
- **Ключ `AnimatedSwitcher` обязан стоять на ПРЯМОМ ребёнке — и различаться.**
  В питании ребёнок всегда был `KeyedSubtree('meals_history')`, поэтому
  переключатель видел «того же ребёнка» и переход «пусто ↔ история» шёл одним
  кадром. Ключи `meals_empty` / `meals_history` теперь на самом содержимом
  (`_buildHistory` возвращает keyed-поддерево). Тот же класс ошибки, что и с
  аватаркой (см. выше).
- **`CustomPainter.shouldRepaint` по ссылке = перерисовка каждый раз.**
  `_DaysBarPainter` сравнивал `old.days != days`, а `lastDays(30)` возвращал
  НОВЫЙ список на каждой пересборке — график из 30 столбиков перерисовывался
  даже когда менялась одна надпись. Список кэшируется (`_recomputeMonth` в
  `_onData`) и сравнивается по содержимому (`listEquals`), а `DayCompletion`
  получил `==`/`hashCode`.
- **Первую запись в ПУСТОЙ истории не растим из нуля.** Пустая подпись выше,
  чем «заголовок дня + карточка нулевой высоты»: блок сначала проседал, потом
  рос — читалось рывком. Переход целиком ведёт `AnimatedSwitcher` + `AnimatedSize`
  (`_grownFromEmptyId` отключает `_GrowIntoPlace`).
- **Заголовок не делит строку с бейджем, если он «главный».** В окне ивента
  заголовок ужимался бейджем «3 / 12» до мелочи; теперь заголовок занимает всю
  строку, а день живёт ТОЛЬКО в бейдже (из `nyEventBody` убран `{0}` — дубль
  «День 3 из 12» под бейджем).
- **Акцент «своей» кнопки брать от бренда, а не `cs.primary`.** На дефолтной
  палитре `primary` сиреневый, и «Забрать» в кровавой карточке ивента читалась
  синей заглушкой. Так же в окне сброса. Тон темы лишь подмешивается
  (`Color.lerp(BrandColors.red, cs.primary, 0.18)`).
- **Два `AnimationController` — `TickerProviderStateMixin`, не `Single…`.**
  Второй `vsync` на одиночном провайдере роняет сборку («multiple tickers»).
- **`Ticker.muted` липнет между `stop()` и `start()` — петля замолкает
  навсегда.** Тикер декора между тиками лежит погашенным (`muted = true`,
  так его «усыпляет» `_SleepyTicker`, пока часы ждут следующего шага), а
  `Ticker.start()` на погашенном тикере кадр не просит: `shouldScheduleTick`
  требует `!muted`. После любого `stop()` → `repeat()` — заморозка фона под
  окном выхода, смена видимости вкладки через `MotionAwareRepeat`, тумблер
  «убрать анимации» — контроллер числился анимирующимся, а тиков не было, и
  разбудить его больше некому: будильник — только `_DecorClock`, а он знает
  лишь тех, кто сам позвал `sleep()`. Так «зависала» скважина медальона на
  ПИН-экране после отмены окна «Выйти». Лечение — снимать `muted` в
  `_SleepyTicker.start()`/`stop()`. Регресс —
  `test/ambient_loop_test.dart` («остановка и повторный запуск оживляют
  спящую петлю»).
- **Зажатие кнопки — ОДНА кривая на входе и отпускании.** `easeOutCubic` за
  150 мс читался щелчком; `easeInOut` за 210 мс — ровное монотонное движение.

- **Блокировка и разблокировка — одно движение.** Обе стороны идут через
  `lockRoute` (`lib/utils/page_transitions.dart`): симметричная проявка с
  одинаковой длительностью вперёд и назад. Раньше «в блок» шёл `slideUpRoute`,
  а «из блока» — `fadeRoute` с другой длительностью, и разблокировка читалась
  рывком. Не подменяйте одну сторону другим маршрутом.
- **Стая птиц гаснет у кромок.** `perfFlockEdgeStops` задаёт прозрачность по
  краям окна полосы перфекционизма: птица мягко входит и уходит, а не
  обрезается `ClipRRect` пополам. Плавность держится на шейдере, который
  применяется и к крыльям (штрих), и к тельцу (заливка) — меняете кромки,
  проверьте оба.

## Таблетки разделов: видимость, подсветка, дальний тап

- **Кегль подписей меряется шрифтом ТЕМЫ, а не «голым» `TextStyle`.**
  `sectionPillFittedSize(...)` получает `baseStyle` из
  `DefaultTextStyle.of(context)`. Раньше замер шёл системным шрифтом: у
  IT-шника (Pixelify Sans), Cyber и «Нового года» подписи шире, кегль выходил
  крупнее, чем влезает, и `FittedBox` поджимал самую длинную подпись — «разделы
  скукоживаются». Запас ячейки в этой же функции (25 px = набивка 8 + значок
  13.5 + зазор 3.5) обязан совпадать с реальной геометрией по той же причине.
- **Кегль не пересчитывается от дрожания ширины.** Ключ кеша —
  подписи + число + системный масштаб (`sectionPillFitStale`), ширина в ключ
  не входит, допуск 16 px. `LayoutBuilder` на первом кадре после перезахода
  отдаёт промежуточную ширину, и каждый пересчёт читался как «разделы на миг
  скукожились». Реальная смена ширины (поворот, другое окно) допуск проходит.
- **Выбранный раздел пишется в prefs при СВОРАЧИВАНИИ, а не только таймером.**
  `_pendingTab` держит выбор в памяти сразу (тап по таблетке), а `_flushTab()`
  отдаёт его на диск на `paused`/`hidden`/`detached`/`inactive` и в `dispose`.
  Иначе запись ждала остановки пружины (до ~1 с) плюс 450 мс — и уход из
  приложения в этом окне возвращал на перезаходе ПРЕЖНИЙ раздел («из Задач
  кидает на Привычки»).
- **Офсет таблетки на остановке пишется только при реальном изменении**
  (`_writeRailOffset`): оба уведомления пересобирают заголовки всех разделов,
  а финиш переезда и так самый дорогой кадр.
- **Кросс-фейд подписи — готовый слой.** Верхний `Text` в `_PillLabel` лежит
  под своим `RepaintBoundary` внутри `Opacity`: глифы растеризуются один раз,
  кадры меняют только прозрачность растра.

- **Видимость таблетки — общий флаг, его нельзя оставлять «с прошлого
  раза».** `sectionPillVisible`, `sectionOffsetByPage`, `sectionPillSnapByPage`
  статические; Home пересоздаётся (разблокировка ПИН, перезапуск), его экраны
  монтируются заново в начале списка. Поэтому `initState` Home чистит карты и
  ставит `sectionPillVisible = true`, а `reportSectionPillOffset` при
  `offset <= kSectionPillShowOffset` возвращает таблетку сам. Без этого она
  «пропадала при старте, хотя не скроллил» и появлялась только после ручного
  скролла (регресс — `test/section_pill_start_test.dart`).
- **Состав ячеек таблетки публикует Home — `sectionCount`.** Таблетка
  считала ячейки сама (`sectionLabels`), а Home — по статическому
  `sectionRcLeaving`. Флаг переживал пересоздание Home (ПИН, перезапуск):
  карусель держала 4 страницы, таблетка 3 ячейки — «три раздела скукожились
  под четыре», а тапы уезжали не туда. Теперь `sectionCount` — `ValueNotifier`
  из Home (`screens.length`), таблетка берёт ровно столько ячеек. Читать его
  надо ВНУТРИ builder'а `AnimatedBuilder`, а не в `build`: нотификатор
  пересобирает только builder, и захваченный снаружи список остаётся старым
  (на этом уже попались). `sectionRcLeaving` — статический флаг + `Timer` —
  принадлежит СТЕЙТУ Home и чистится в `initState`; не оставлять его
  статике «на потом». Регрессы — `test/section_pill_rc_cell_test.dart`,
  `test/section_pill_start_rc_test.dart`.
- **Сохранённую вкладку зажимать по числу страниц.** `last_home_tab` = 3 при
  выключенных «Проверках» уходил в `PageController(initialPage: 3)` при трёх
  страницах, и первый же кадр перекидывал карусель на «Задачи» — «с трёх
  разделов кидает на второй». Зажим — `0..screens.length - 1`.
- **Клик таблетки — ОДИН, через `Sounds`.** `InkWell` по умолчанию играет
  `Feedback.forTap` (системный клик) мимо тумблера «Звуки»: с нашим
  `Sounds.click()` таблетка щёлкала дважды. `enableFeedback: false` + один
  `Sounds.click()` на тап.
- **Горит РОВНО один раздел — ближайший.** Правило вынесено в чистую функцию
  `sectionPillGlow(page, index, count)`: раньше считалась доля близости, и в
  середине пути горели два соседа разом («две красные подписи, пока держишь
  палец»). Тест — `test/section_pill_glow_test.dart`.
- **Дальний тап (первый ↔ последний) — ТА ЖЕ пружина, что и на соседний.**
  В `_onTabTap` при `distance >= 1.5` нет ни `jumpToPage`, ни своей
  анимации: тот же `_pageSpring.to`, то же движение содержимого и капсулы
  (владелец: «прыжок тот же должен быть, как при переключении с одного на
  следующий»). Отличие одно: подсветку подписи ведёт `sectionPillJump`
  (from/to/t, `t` считается из реальной страницы в `_onPageScroll`), и
  меняется она РОВНО один раз, на середине — иначе капсула, проезжая
  соседей, пережигала бы их красным. `_jumpFrom/_jumpTo` живут только на
  время переезда.
- **Ячейка сжимается под пальцем (0.955, 240 мс / 320 мс).** Владелец просил
  отдачу-сжатие; возврат длиннее прежних 760 мс читался «съёжилась и
  расползается», поэтому он короткий.
- **Фон отдачи под карточкой гаснет ВМЕСТЕ со свайпом.** `PressTintBehind`
  читает `progress × fade`, где `fade` = `_swipeAnim` из `PressScaleScope`:
  прогресс нажатия при входе в свайп больше НЕ обнуляется кадром (регресс —
  `test/press_tint_swipe_test.dart`).
- **Отпускание ГАСИТ подложку всегда, даже если анимация на нуле.**
  `_up`/`_cancel` вызывали `reverse()` только при `value > 0`, а тап,
  попавший на доводку карусели (пересборка в том же кадре), заставал
  подложку на нуле: `reverse()` пропускался, а уже запущенный прямой ход
  доезжал до 1 — красная плашка под пальцем оставалась залитой НАВСЕГДА.
  Правило: проверять `value > 0 || isAnimating`, а не только значение.
  Регресс — `test/section_pill_press_test.dart` (серия тапов во время
  доводки и быстрые тапы: альфа подложки обязана упасть к нулю).
- **У подложки зажатия свой канал.** `PressScale._tintCtrl`: вход 300 мс,
  выход 560 мс, `easeInOutSine`. Раньше фон шёл кривой вдавливания и
  наследовал длительность карточки (местами 160 мс) — читалось вспышкой.
  Теперь «плавнее везде» получается само, без правки каждой карточки;
  `PressScaleScope.progress` отдаёт именно этот канал. Регресс —
  `test/press_tint_fade_test.dart` («не наследует темп карточки»).
- **`pressOverlay` не меняет раскладку: `StackFit.passthrough`.** Подсветка
  лежит `Stack`-слоем ПОВЕРХ содержимого, а `Stack` по умолчанию раздаёт
  детям СВОБОДНЫЕ ограничения — шляпка клавиши в `Expanded` сжималась до
  ширины буквы и липла влево («клавиши съехали влево и не под фон»), то же
  с плитками звука. Регресс — `test/press_overlay_layout_test.dart`.

## Списки: полки, цвета секций и похвала

- **Цвета секций — один источник правды.** `lib/utils/section_tints.dart`:
  «Полезные» (привычки) и активные задачи — ОДИН светло-зелёный
  (`SectionTints.active`, `_activeLight`), архивная полка задач — приглушённый
  сине-серый (`completed`), «Вредные» — красный (`harmful`). Цвета адаптивны к теме
  (на тёмном фоне берётся осветлённый оттенок). Не заводите свой `Colors.green`
  в отдельном экране — разделы сразу читаются как из разных приложений.
  Контраст заголовков к фону стережёт `test/task_shelves_test.dart` (WCAG AA).
- **Заголовки секций — только текст.** У «Архивные»/«Полезные»/«Вредные» нет
  линии-разделителя (`Divider` убран): он читался как случайная полоса.
  ВОЗВРАЩАТЬ `Divider` не нужно — это уже пробовали и откатили.
- **Активные задачи — без заголовка.** Они и есть основной список, подпись
  «Активные» подписывала очевидное. Заголовок несёт только архивная полка
  («Архивные» / Archived / Archivées, ключ `tasksSectionDone`); ключ
  `tasksSectionActive` убран за ненадобностью.
- **Архивная полка появляется и сворачивается плавно.** Первая выполненная
  задача рождает полку; чтобы список не «щёлкал», появление ведёт `_splitReveal`
  (фейд через `SliverFadeTransition` + растущий зазор, заголовок И сами карточки
  через `SizeTransition` — высота полки набирается плавно, а не кадром).
  Длительность 460 мс, кривая `easeInOutCubic` (нулевая скорость на обоих
  концах — нет «толчка»). `reveal` прокидывается в `_taskSliver` параметром;
  ключ элемента (`ValueKey('item_task_<id>')`) обязан остаться на САМОМ внешнем
  узле — `SliverReorderableList` падает с «All list items must have a key»,
  если ключ «съедает» обёртка. Видимость полки — флаг `_archiveVisible`, а НЕ «done не
  пуст»: когда уходит последняя архивная задача, полку надо успеть свернуть.
  Переходы ловит слушатель сервиса `_syncArchive` (снятие галки, удаление
  свайпом — любое изменение списка), а не только тап по галке.
- **Галка задачи снимается.** Повторный тап по выполненной задаче возвращает
  её из архива в активный список (в `TaskService.toggle` это просто `!done`).
  Похвалу Ады выдаём только за ОТМЕТКУ (`wasDone`), не за снятие.
- **Переезд карточки читается как движение.** Только что отмеченная задача
  «приезжает» на полку выполненных (420 мс): `_cardDrop` даёт съезд сверху
  (`_cardDropSlide`, доля высоты карточки — не пиксели, чтобы не читать
  `.value` в `build`) + фейд + `SizeTransition`. Метка `_justCompletedId`
  снимается в `whenComplete`, чтобы лишние слои не висели на карточке всегда.
- **Похвала за задачу — одна строка и разная.** `AiGuideService.taskDoneLine`
  чередует варианты по индексу в prefs (соседние отметки не повторяются),
  круглые вехи (5/10/25/50/100…) дают особую строку. Одна строка — требование
  к снекбару (без переносов). Регресс-тест — группа «Похвала за выполненную
  задачу» в `test/services_test.dart`.
- **Нормализация привычек — на ЛЮБОМ входе.** `HabitService._normalizeForToday`
  обязана пройти не только `load`/`toggle`/`normalizeIfDayChanged`, но и
  `add()`/`update()`: иначе привычка, записанная формой/импортом/Аdой, хранит
  «мёртвый» стрик (пропущенный день), который схлопывается лишь при следующем
  `load` — «одни счётчики сбросились, другие нет». Побочный эффект: фикстура
  вида `Habit(streak: 10)` без `lastDoneDate` теперь честно обнуляется при
  `add()` (это «мёртвые данные») — в тестах задавайте живой стрик через
  `doneToday: true` + `lastDoneDate: HabitService.mskToday()`.
- **Стрик не раздувается повторными тапами.** Один день — одна ступень:
  `check → uncheck → check` возвращает ту же цифру, а не +2; расписание и
  снятие в тот же день проверяются `test/habit_streak_test.dart` (ежедневная,
  расписание, длинная серия 14→15→14→15).

## Ада: ярлык на иконке и плитка быстрых настроек

- Долгое нажатие на иконке (`res/xml/shortcuts.xml`) и плитка `AdaTileService`
  поднимают `MainActivity` с `agysha_open_ada_chat=true`; дальше нативная
  метка идёт тем же путём, что пузырь Ады.
- **Явная просьба открывает чат ПОВЕРХ PIN.** `_openAdaFromBubble` при
  `aiLockScreenVisible` открывает сразу (`overLock`), а при `!_homeReady`
  (сплэш/первый кадр) ждёт в `_pendingAdaOpen`; `_pushHome` зовёт
  `_flushPendingAda`. `_goLock` возвращает открытый чат над замком. Обычный
  запуск сюда не попадает: метка одноразовая (`shouldOpenAdaChatOnLaunch`),
  поэтому «Ада сама на пинкоде» не возвращается. `_goSplash` обязан снова
  сбрасывать `_homeReady`.
- Под ответами Ады — «Отправлено 06.12» (`AdaSentStamp`), дата только
  числами; под «Agnes • модель» — золотая `AdaVipBadge`, когда отвечает
  свой ключ.
- Плитка рисуется монохромным `ic_tile_ada` (глаза/улыбка — прозрачные окна
  через `fillType="evenOdd"`, иконка только API 24+), ярлык — цветной
  `ic_shortcut_ada`. Плитка добавляется из настроек Ады
  (`requestAdaQuickTile`, Android 13+); Android 14 запускает её через
  `PendingIntent`.

## Доступность

- У кастомного `VolumetricSwitch` есть `semanticLabel` — задаём для важных
  настроек. `SmoothTooltip` кладёт свою подпись в дерево доступности как
  `Semantics(tooltip:)`, поэтому значки шапки (обновить/статистика/настройки)
  озвучиваются, а не читаются как «кнопка». `tooltip`, а не `label` — чтобы
  не дублировать подпись там, где у ребёнка уже есть текст/`Semantics.label`.

## Звуковой дизайн

- `lib/services/sounds.dart` — `Sounds` парный к `Haptics`: там тактильная
  отдача, здесь короткий штатный `SystemSound` (`click`). Свои WAV-ассеты НЕ
  нужны: `SystemSound` мгновенен, вписан в системную громкость «касаний».
- **Выключены по умолчанию** (`Sounds.enabled = false`) — звук навязчивее
  вибрации, его включает сам человек. Флаг читается ДО первого кадра
  (`main.dart`, `Future.wait`), иначе отклик успеет прозвучать до применения
  настройки. Тумблер — в настройках рядом с вибрацией (`settings_screen.dart`),
  ключ `setting_sounds` в `SettingsService`.
- Звук — только подтверждения (отметка задачи/привычки/проверки реальности,
  само включение тумблера). Будильники и уведомления идут своим громким
  каналом (`NotificationService`) — `Sounds` туда не лезет.
- Тест звуков: `SystemSound` шлёт `SystemSound.play` на `flutter/platform` с
  **JSON-кодеком**, поэтому `setMockMethodCallHandler` его «портит»
  (`FormatException: Message corrupted`). Перехват — только бинарный:
  `setMockMessageHandler(SystemChannels.platform.name, …)` с
  `platformChannel.codec.decodeMethodCall(...)` (см. `preferences_test.dart`).

## Профиль «Agysha-юзера»

- Экран — `lib/screens/profile_screen.dart`, состояние — `lib/services/profile_service.dart`
  Карточки (шапка, имя, онлайна, музыка, рейтинг, очки, подарки, события)
  вынесены в part-файл `lib/screens/profile_cards.dart` как
  `extension _ProfileCards on _ProfileScreenState`. `setState` защищён и
  снаружи не вызывается: из расширения он идёт через `refreshUi(...)` —
  та же одна перерисовка на вызов. Так файл экрана держится около 1.8 тыс.
  строк вместо 3.2 тыс., а поиск нужной карточки не требует листать логику.
  (синглтон-`ChangeNotifier`), аватарки — `lib/widgets/profile_avatar.dart`
  (индекс варианта стабилен, поэтому друг не «перекрашивается» между запусками).
  Аватарки — «стеклянный» красный шар: мягкий `RadialGradient` (светлое пятно
  сверху-слева), чистая обводка, значок варианта и два белых блика-«зайчика».
  Смена варианта — плавный кросс-фейд со «проявлением» (`AnimatedSwitcher`
  с `ScaleTransition`), а не подмена кадром; обводка выбора в пикерах —
  `AnimatedContainer`. Глубокое свечение (glow) в шапке профиля не возвращать:
  оно уже ловило блик.
- Профиль (имя, аватарка, друзья, музыка) читается в общем стартовом
  `Future.wait` (`main.dart`), как остальные сервисы. Онлайн-статус вынесен
  ОТДЕЛЬНЫМ ключом в `SharedPreferences` (`profile_online`), потому что его
  читают и шапка (`OnlineDot`), и экран профиля, и он не должен тянуть разбор
  всего файла профиля.
- **Смена имени — последовательная проявка, а не кросс-фейд.** В
  `_TitleWithDot` старое имя сначала полностью гаснет (`switchOutCurve` —
  `Interval(0.50, 1.0)`), и только потом проявляется новое. При
  одновременном fade-in/fade-out два текста полсекунды лежали друг на друге
  и читались мусором; сдвиг по Y тоже убран. Ширина/кружок по-прежнему
  едут одним `_TitleMetricsTween`, поэтому второй кружок не появляется.
  Регресс — `test/classified_title_test.dart` («старое имя гаснет до
  появления нового»).
- Кружок онлайна (`lib/widgets/online_dot.dart`) в шапке стоит СПРАВА от
  ПОСЛЕДНЕЙ буквы заголовка, почти вплотную, по СЕРЕДИНЕ её высоты (не над
  буквой — «слишком высоко» уже отклонено). Позиция считается по реальной
  геометрии текста (`TextPainter.getBoxesForSelection`): `dotCx =
  lastGlyph.right + _gapX`, `dotCy = lastGlyph.center.dy`. `Stack` хит-тестит
  только внутри своих границ, поэтому рамка заголовка раздута на недостающие
  поля по всем четырём сторонам (`padTop`/`padBottom`/`padRight`), а текст
  сдвинут на ту же величину. Новогодняя шапка убрана. Если в профиле сохранено
  короткое имя, вместо «Agysha» показывается оно — плавным `AnimatedSwitcher`
  (520 мс, `AnimatedBlurTitle` слушает `ProfileService`).
- Тап по имени в шапке прячет его в бейдж `CLASSIFIED` (pref `title_blurred`).
  Переход — ПО БУКВАМ, как в полях ввода: имя гаснет справа налево и мягко
  уезжает влево, затем `CLASSIFIED` набирается слева направо. Обратно —
  бейдж стирается, имя набирается. Рисует `TypingText`
  (`lib/widgets/typing_text.dart`, те же 420/220 мс и волна 8 мс, что у
  `SmoothTyping`), а не `Text`: у заголовка нет курсора и IME. В любой момент
  виден РОВНО ОДИН слой: пока имя не стёрто, бейдж ещё не начинается; на
  возврате — наоборот (`_ReverseLetterCurve`). Частые тапы меняют только
  цель `animateTo`, поэтому слои не смешиваются. Никаких полос, цветных
  двойников, сканлайнов, `MaskFilter` и `BackdropFilter` (старый
  `_CyberGlitchEffect` и полоса `_ClassifiedVeil` удалены). Оба слоя лежат
  в `Stack` и держат ширину, иначе у короткого имени шапка расширялась бы на
  переходе и кружок онлайна прыгал. Это держит
  `test/classified_title_test.dart` (в том числе короткое имя «Я» и серия
  частых тапов).

  Один `AnimationController` (0 — имя, 1 — бейдж) и `animateTo`: смена цели
  на лету не оставляет два слоя видимыми, текст и бейдж лежат в
  `RepaintBoundary`, масштаба в переходе нет — он мыл глифы.
- Смена статуса кружка (красный ↔ пустой) идёт ПЛАВНО и МЕДЛЕННО (640 мс,
  `AnimatedContainer` + `AnimatedScale`), «пустой» — прозрачная середина с
  тонким кольцом. При зажатии кружок мягко «вдавливается» (`PressScale`), фон
  тапа подсвечивается со СКРУГЛЕНИЕМ, а не квадратом. Учитывает
  `MotionPrefs.shouldReduceMotion` (при «убрать анимации» — мгновенно).
- В шапке профиля кружок стоит СЛЕВА от имени (тап переключает статус), строки
  «В сети / Не в сети» нет. Зона тапа кружка (30 px) шире глифа, поэтому пару
  «кружок + имя» сдвигаем на её «свес» (`_dotOverhang`), чтобы по центру
  карточки осталось имя. Зазор между кружком и именем минимальный (1 px).
  Без имени в шапке показывается «Аноним» (ключ `profileAnonymous`) — это уже
  пробовали менять на «Как вас звать?» и откатили; приглашение «Как вас звать?»
  живёт ТОЛЬКО в поле ввода (`profileNameHint`, hint поля). Смена имени —
  плавный `AnimatedSwitcher`.
- **Поле очков друга — `readOnly: true` + своя `InlineKeyboardShelf`.**
  Иначе `TextField` поднимал системный IME и закрывал собственную панель:
  владелец видел «встроенную» клавиатуру вместо привычной. `onTap` лишь
  раскрывает панель и просит фокус для курсора.
- Поля профиля (имя, имя друга, очки) — как остальные поля приложения:
  `SmoothTyping` (плавные буквы), `magnifierConfiguration: disabled`, короткое
  `minimalContextMenuBuilder`, плоская заливка без рамки
  (`_fieldDecoration`).
- **Короткое имя — максимум 10 символов** (`ProfileService.maxNameLength`).
  Поле ввода обрезает набор через `LengthLimitingTextInputFormatter`, счётчик
  под полем скрыт (`counterText: ''`), а сервис режет имя и сам (на случай
  прихода извне). Пробелы по краям снимаются.
- Кнопки профиля — капсульные (`_roundButtonStyle`, `StadiumBorder`) в тоне
  `FilledButton.tonal` и с отдачей `PressScale`, как кнопки настроек.
- **Система очков «Agysha-рейтинг»** — `lib/services/score_service.dart`
  (синглтон-`ChangeNotifier`). Копилка ПОЖИЗНЕННАЯ: очки только прибавляются
  и НЕ отбираются при снятии галочки или потере стрика — иначе цифра ничего
  не значит. Счёт ведётся ПО КАТЕГОРИЯМ (`ScoreKind`: привычка, задача, Ада,
  приём пищи, проверка реальности, активный день), веса — в `ScoreWeight`.
  Начисление подключено в сервисах действий (`habit_service` на toggle→done,
  `task_service` на переход в done, `ai_guide_service` на сообщение Аде,
  `nutrition_service.add`, `reality_check_service`). Активный день —
  `markActiveDay()`: один раз в сутки, защита ключом дня от «фарма» тапами.
  Загрузка — в общем стартовом `Future.wait` (`main.dart`).
- Рейтинг — локальный: свой счёт (`ProfileService.localScore()`) = копилка
  `ScoreService().total` + текущие стрики привычек + выполненные задачи +
  бонус за активные дни; друзья добавляются вручную. Общего сервера у приложения
  нет, поэтому «онлайн»-рейтинг пока локальный; сеть нужна только для
  открытия событий в браузере (`url_launcher`).
- `_Card` в профиле — это `Material`, а не голый `DecoratedBox`: `ListTile`
  рисует чернильные волны на ближайшем `Material`, иначе Flutter роняет
  assertion «ListTile background color or ink splashes may be invisible».
- Своя музыка копируется в приватную папку (`getApplicationDocumentsDirectory()
  /sounds`) — путь из общего хранилища/кэша переживёт не всякий день. Играет
  через общий сервис `lib/services/music_service.dart` (`MusicService`,
  синглтон): плеер живёт вне экрана, поэтому уход с профиля НЕ обрывает трек.
  Зациклено всегда (`ReleaseMode.loop`).
- **Музыка профиля — подборка до 15 треков** (`ProfileService.maxTracks`),
- **Иконка play/pause — морфинг, а не два значка.** У `AnimatedSwitcher`
  уходящий и приходящий `Icon` какое-то время лежат в одном `Stack`; при
  частых тапах на экране оказывались две кнопки сразу. `TrackRow` использует
  `AnimatedIcon(AnimatedIcons.play_pause)` с `TweenAnimationBuilder` — кадр
  всегда один.
- **Артефакты: медальон с кантом и воздух вокруг полосы.** `ArtifactEmblem`
  получил радиальный камень, металлический кант (`_EmblemBevelPainter`),
  блик, нижний отсвет и четырёхлучевую искру; плавающие талисманы шапки
  рисуются тем же эмблемой (30 px), а не отдельным чёрным кружком. В полосе
  артефактов сверху/снизу по 10 px воздуха (`height: 230` + `ListView.padding`):
  иначе верхняя кромка при наклоне и её тень уходили за вьюпорт.
  Страницы «куба» в окне артефакта тоже получили 10 px воздуха сверху и
  угол 40° (было 58°), чтобы верх не уходил под полоску-ручку.
  модель `MusicTrack` (id, path, title, addedAt). Старое одиночное поле
  `musicPath`/`musicTitle` читается как подборка из одного трека (обратная
  совместимость) и дублируется при сохранении — мини-плеер не сломался.
  Подписи треков — не имена файлов, а «человеческие» названия из пула
  (`_funSongTitle`); пул большой, а имя трека ещё и замешивается хвостом
  (` · live`, ` (nocturne)`…), чтобы у двух разных звуков почти никогда не
  выходила одна подпись. Повтор того же ФАЙЛА не добавляется: экран считает
  SHA-256 содержимого и зовёт `hasTrackWithFingerprint` (`crypto` в
  зависимостях) — сравнение по байтам, а не по имени файла.
  `MusicPulseRing` — НЕ переливающееся кольцо: от кнопки расходятся
  монотонные волны (одна краска, только радиус и альфа), тонкая опорная
  кромка держит пульс между волнами. Никаких `MaskFilter` и `SweepGradient`. Карточка музыки: переход «пусто ↔ подборка» тянет ОДИН
  `AnimatedSize` (высота) + `AnimatedSwitcher` (проявка), строки — `_TrackRow`
  с пульсирующим кольцом; добавление «врастает», удаление схлопывается
  (`_removingTrackIds`). На пределе кнопка «Добавить» гаснет.
- Кнопка-действие листа (например, «Добавить» в листе друга) — ОТДЕЛЬНАЯ
  широкая кнопка под полями, а не клавиша внутри панели ввода: встроенная в
  ряд клавиша отъедала место у набора и читалась как ещё одна буква.
- Питание живёт в том же стиле, что привычки и задачи: свайп влево удаляет
  (красная плашка), долгое нажатие закрепляет/снимает закреп. История и
  строка приёма пищи идут под ОДНИМ `AnimatedSize`; у `SwipeToDelete` есть
  `resizeDuration: null`, чтобы высоту тянул только внешний `AnimatedSize`
  (иначе две анимации высоты спорили и строка «прыгала»).
- Тест экрана профиля не делает файловый I/O внутри `testWidgets`
  (fake-async виснет): профиль читается в `setUp` (настоящая async-зона), а
  сам виджет-тест только рендерит и скроллит.

## Системный сплэш на запуске (Android)

- Системный сплэш Android 12+ ОТКЛЮЧИТЬ НЕЛЬЗЯ: система рисует его сама на
  каждом холодном/тёплом старте. Убрать его «из глаз» можно только одним
  способом — сделать ровно того же цвета, что первый кадр приложения.
- Три цвета, которые обязаны совпадать (их держит
  `test/boot_backdrop_colors_test.dart`):
  `android/app/src/main/res/values/colors.xml` → `brand_background` (#FFF8F6,
  он же `surface` светлой темы) и `window_background` (#17181C, тёмная);
  `@drawable/launch_background` (светлая + `drawable-v21`, оба на
  `@color/brand_background`); `drawable-night/launch_background` на
  `@color/window_background`; и `kBootBackdropLight/kBootBackdropDark`
  в `lib/main.dart`. Разъедутся — на телефоне снова будет «вспышка при
  запуске». НЕ возвращать `@android:color/white` и `?android:colorBackground`
  (на MIUI/Realme второй — серый).
- Иконка системного сплэша — `@drawable/splash_blank`, и это обязан быть
  `<vector>` с явными `android:width/height` и хотя бы одним `<path>`:
  у `<shape>` нет intrinsic-размера, и прошивки (Realme UI, MIUI) подставляют
  вместо неё ЛОНЧЕР-ИКОНКУ — та самая «аватарка с фоном» на старте.
  Атрибута `android:windowSplashScreenIconSize` в Android НЕ существует:
  с ним падает сборка.
- **Свой сплэш держит логотип до данных.** `SplashScreen.ready` — это
  `_dataReady` из `main.dart`; пока он не завершён (или не истёк 2.5-секундный
  бюджет), финальное растворение не начинается. Растворение живёт на
  отдельном `_exitCtrl`, а не в хвосте мастер-контроллера: иначе картинка
  гасла, `onDone` звал `_goHome`, а тот ещё ждал сервисы — после ввода PIN
  человек видел долгий пустой экран. `onDone` после сплэша зовёт
  `_goHome(dataReady: true)`, чтобы не ждать данные второй раз.
  Регресс — `test/splash_waits_for_data_test.dart`.
- `_BootBackdrop` в `main.dart` рисует первый кадр до тяжёлой инициализации,
  и его цвет выбирается по СИСТЕМНОЙ яркости — так же, как Android выбирает
  `values-night` для окна.

## Системная палитра обоев: обновление после смены обоев

- `DynamicColorBuilder` читает палитру ТОЛЬКО в `initState`. Процесс переживает
  смахивание задачи и возврат из фона, поэтому после смены обоев «системная»
  тема оставалась прежней — даже когда приложение «перезапускали» без смерти
  процесса. Теперь `_refreshDynamicColor()` зовётся на `resumed`, в
  `refreshApp()` и при переключении на `system`/`systemLight`; у билдера
  `GlobalKey<DynamicColorBuilderState>`, у него перечитывается палитра.
- **Одного Dart-перечитывания мало.** Android кэширует `ColorStateList` в
  `ResourcesImpl`, и `getCorePalette` отдаёт цвет ПРОШЛЫХ обоев. Канал
  `com.wetcorp.agysha/dynamic_color` (`invalidate`) нативно зовёт
  `Resources.updateConfiguration(текущая_конфигурация, metrics)` — это чистит
  кэш, макет не меняется. Сначала сброс, потом `initPlatformState()`.
  Не переставлять порядок: чтение до сброса вернёт старую палитру.
- `updateConfiguration` устарел, но жив; вызов обёрнут в `@Suppress` и
  try/catch, ошибка не роняет приложение. Кэш чистим и у `applicationContext`
  (именно его читает `dynamic_color`), и у активности.
- Проверка Dart-стороны — `test/dynamic_color_refresh_test.dart` (канал
  дёргается на Android и молчит на других платформах). Нативный вызов без
  устройства не проверить: собирать через CI.

## Тесты: склонность к хрупкости и как её лечим

- Регресс-тесты «кругов» (`test/polish_round_*_test.dart`) в основном читают
  ИСХОДНИК и проверяют `src.contains('...')`. Это ловит конкретную правку, но
  ломается от любой косметики (переименование приватного метода, перенос
  строки) и при этом пропускает настоящую поломку, если нужное слово ещё
  осталось в файле. Такие проверки не удалять разом — их многое держит, — но
  для нового поведения писать поведенческий тест.
  Список того, что ещё читает исходник, лежит в
  `tool/test_source_allowlist.txt` с причиной у каждого файла, и
  `tool/check_test_sources.py` (CI job `test-policy`) не даёт списку расти:
  новый скан исходника без записи в allowlist валит сборку, а устаревшая
  запись (файл больше не сканирует) — тоже. Законные исключения — манифест,
  XML, workflow и shell-скрипты: их виджет-тест не монтирует.
  Пример перевода: `theme_drum_live_test.dart` проверял `_syncHub()` и
  `onCommit` по тексту, а теперь подпись-за-пальцем и «тема только на
  остановке» проверяются в `settings_ui_polish_test.dart` на живом барабане.
- Примеры перевода (бери за образец при следующем):
  * `test/widget_polish_behaviour_test.dart`: «крутится ли значок обновления»,
    «встаёт ли тикер кольца музыки на паузе» — по `transientCallbackCount`;
  * `test/ada_launch_intent_test.dart`: канал `com.wetcorp.agysha/launch`
    поднят как настоящий Android; метка холодного старта открывает чат один
    раз и стирается (иначе чат всплывает на каждом возврате);
  * `test/habits_strike_style_test.dart`: настоящий `HabitsScreen`, проверка
    что цвет/прозрачность из `StrikeStyle` доходят до `AnimatedStrikeText`.
- Искать `find.text` у текста, который рисуется `RichText` (зачёркивание),
  бесполезно — он ноль виджетов. Ищи по типу виджета/предикату.
- `readLibrary(...)` из `test/source_scope.dart` собирает библиотеку вместе со
  всеми `part`-файлами, поэтому вынос кода в part-файл такие тесты не ломает.
- Полный прогон идёт ~5 минут и требует `-j 1`: параллельный уходит в OOM на
  4 ГБ. Для быстрой локальной петли есть `tool/test_fast.sh` — гоняет только
  связанные с изменением тесты плюс дымовые; `tool/test_fast.sh --all` — полный.
- `flutter test` в `testWidgets` крутит fake-async: реальный файловый I/O и
  `pumpAndSettle()` на бесконечных анимациях висят. Крутить время дискретными
  `pump(Duration)`.

## Зачёркивание: одна змейка на всё приложение

- Рисует `lib/widgets/animated_strike_text.dart`. ГЛАВНОЕ: у `Paint` обязателен
  `..style = PaintingStyle.stroke`. Без него работает `PaintingStyle.fill`,
  `strokeWidth`/`strokeCap` игнорируются, и `drawPath` закрывает волну в тонкую
  замкнутую фигуру — на экране вместо толстой змейки рваная нитка в 1–3 px.
  Именно эта строка однажды выпала, и пользователь увидел «кривое зачёркивание».
- Прозрачность линии — `StrikeStyle.lineAlpha`. В `AnimatedStrikeText` НЕЛЬЗЯ
  принудительно ставить цвету `alpha: 1.0`: там это стояло, и прозрачность
  не работала вообще (владелец менял настройку и видел «не изменилось»).
- Переменные: толщина `max(2.4, fontSize * 0.11)`, амплитуда
  `max(1.6, fontSize * 0.085)`, период `max(72.0, fontSize * 5.4)`, шаг
  `max(1.0, period / 34)`. Рисуется непрерывной полилинией (`lineTo` по мелкому
  шагу), не кубическими сегментами: у `cubicTo` на стыках перо ложилось дважды.
- Цвета и прозрачность текста — только через `lib/widgets/strike_style.dart`
  (`StrikeStyle.textStyle/textColor/lineColor`). Это общий вид для привычек,
  задач и проверок реальности; тест `test/strike_line_pixels_test.dart` падает,
  если экран снова задаёт цвет на месте.
- Проверять вид нужно ПО ПИКСЕЛЯМ, а не словами в исходнике (иначе пропустишь
  случай «свойство есть, но не действует», как с `PaintingStyle`). В
  `flutter test` шрифт Ahem рисует буквы квадратами — для линии это нормально.
  Для «посмотреть глазами» есть `tool/render_strike_preview.dart` (рендер в
  PNG настоящими шрифтами, `/tmp/strike_preview.png`) и
  `tool/measure_strike.py` (толщина min/med/max, размах волны, рывки).
  Ожидание на 3× рендере: толщина ~7 px (≈2.5 px на экране), волна
  ~10–11 px. Линия НАМЕРЕННО тонкая и полупрозрачная (`StrikeStyle.lineAlpha`
  = 0.62): сплошной толстый алый владелец назвал маркером поверх букв.
- Начертание берётся из темы: `titleMedium` полужирный. НЕ задавать
  `fontWeight` в `StrikeStyle.textStyle` — однажды там стоял `regular`, и
  все три экрана разом «сменили шрифт» (так это и выглядело для владельца).

## Публикация в F-Droid / IzzyOnDroid

Полная инструкция — `docs/publishing-fdroid.md`. Ключевое, чтобы не наступать
на грабли повторно:

- **Рецепт сборки** лежит в `fdroid/metadata/com.wetcorp.agysha.yml`. Это
  копия того, что уходит в MR в `fdroid/fdroiddata`; структуру проверить можно
  `python3 -c "from fdroidserver import metadata; ..."` или `fdroid lint` внутри
  клона fdroiddata (в пустом каталоге lint ругается на категории — конфиг пуст).
- **F-Droid собирает универсальный APK** (`build/app/outputs/flutter-apk/app-release.apk`),
  а не `--split-per-abi`. Причина: Flutter при сплите прибавляет к `versionCode`
  `1000 * индекс ABI` (arm=1000, arm64=2000, x64=4000 — см.
  `FlutterPluginConstants.ABI_VERSION`), и APK перестаёт совпадать по номеру с
  тем, что ждёт F-Droid. Универсальный APK сохраняет `versionCode` из pubspec.
- **`flutter.sdk` в `android/local.properties`.** `android/settings.gradle.kts`
  читает его и падает без него. `flutter build` пишет файл сам, но F-Droid-сборке
  безопаснее добавить явно: `echo "flutter.sdk=$$flutter$$" >> android/local.properties`
  в prebuild.
- **Подпись — руками НЕ трогать.** `android/app/build.gradle.kts` жёстко
  ссылается на `signingConfigs.getByName("release")` и без `key.properties`
  упал бы на `:app:packageRelease`. Но fdroidserver сам вызывает
  `common.remove_signing_keys()` в `prepare_source` — это происходит ДО
  `prebuild`, и он вырезает и блок `signingConfigs { ... }`, и строку
  `signingConfig = ...` (проверено на этом `.kts`: сносит обе). После этого
  release собирается неподписанным, а F-Droid подписывает APK своим ключом.
  Никакой `sed` с подменой на debug в рецепте не нужен — раньше он был и
  оказался лишним. `remove_signing_keys` понимает и Groovy, и Kotlin DSL.
- **Снятие `REQUEST_INSTALL_PACKAGES`.** Разрешение объявлено в манифесте ради
  самообновления, а в F-Droid-сборке оно выключено — оставлять его нельзя
  (F-Droid помечает как «не используемое» и просит убрать). Рецепт вырезает
  строку в prebuild: `sed -i -e '/REQUEST_INSTALL_PACKAGES/d'
  android/app/src/main/AndroidManifest.xml`.
- **Память Gradle.** `android/gradle.properties` подогнан под домашнюю машину
  (`-Xmx1024m`, `workers.max=1`) — на buildserver этого мало, `assembleRelease`
  умирает с «JVM garbage collector is thrashing» (та же болезнь, что ловили в
  CI, см. «Память Gradle»). Рецепт в prebuild поднимает значения ровно как
  CI-шаг: `jvmargs=-Xmx4g -XX:MaxMetaspaceSize=1g -XX:ReservedCodeCacheSize=256m
  -XX:+UseParallelGC`, `workers.max=4`, `kotlin.daemon.jvmargs=-Xmx1g`. Дефолт
  buildserver — 1 CPU / 2048 MB; трёхпроходный ретрай с меньшим heap спасает не
  всегда, поэтому подъём обязателен.
- **Build-tools и platform.** AGP 9.1.1 по умолчанию требует build-tools
  **36.0.0** (не 33!) и `compileSdk 37` → нужен `platforms;android-37.0`.
  В образе buildserver предустановлены только до `build-tools;33.0.0` и
  `platforms;android-33`, поэтому prebuild обязан звать `sdkmanager
  "platforms;android-37.0" "build-tools;36.0.0"`. Имена пакетов — именно с
  `.0` у платформы (в fdroiddata так у 105 рецептов).
- **Java на buildserver.** Образ на Debian trixie, `default-jdk-headless` =
  **openjdk-21**. AGP 9 требует Java 17+ → `sudo` с установкой JDK в рецепте НЕ
  нужен (в отличие от старых рецептов с `apt-get install openjdk-21`).
- **Самообновление выключено в F-Droid-сборке** через
  `--dart-define=AGYSHA_NO_SELF_UPDATE=true` → `kSelfUpdateEnabled = false`.
  Флаг обязан гасить ОБА места: таблетку обновления в Настройках И тихую
  ежедневную проверку `UpdateService.instance.silentDailyCheck()` в `main.dart`.
  Забыть второе легко — тогда F-Droid-сборка молча ходит в GitHub API.
- **AntiFeature `NonFreeNet`.** Ада ходит к сторонним бесплатным LLM-провайдерам
  (OpenRouter, Poolside и др. в `lib/services/ai_guide_service.dart`). F-Droid
  это допускает как Anti-Feature (предупреждение), но не блокирует включение.
- **IzzyOnDroid приложение с Адой НЕ примет.** Их App Inclusion Policy прямо
  запрещает фронтенды к LLM и «vibe-coded» приложения. Раздают они бинарники
  разработчика, так что для подачи туда нужна отдельная сборка БЕЗ Ады. Начинать
  с IzzyOnDroid бессмысленно — сначала F-Droid.
- **Fastlane-метаданные** в `fastlane/metadata/android/{en-US,ru,fr}/`: title,
  short_description, full_description, icon (512×512), phoneScreenshots,
  changelogs/`<versionCode>`. Их читают и F-Droid, и IzzyOnDroid. Лимиты:
  `short_description` ≤ 80 символов и БЕЗ точки в конце, changelog ≤ 500.
- **Порядок подачи.** Рецепт обязан указывать `commit:` на коммит, где уже есть
  и `fastlane/`, и флаг `AGYSHA_NO_SELF_UPDATE` в `update_service.dart` —
  иначе сборка выйдет со старым кодом. Такой коммит — обычный пуш в `main`:
  он же триггерит `ship.yml`, который бампает версию и выпускает релиз. Поэтому
  порядок такой: (1) коммит с `fastlane/` + флагом уходит в `main`; (2) рецепт
  указывает на него и на актуальные `versionName`/`versionCode`; (3) копия
  рецепта — MR в `fdroiddata`. Нельзя ссылаться на коммит, которого нет на
  GitHub: F-Droid клонирует именно его. Версию (`Builds.versionName`,
  `versionCode`, `CurrentVersion*`) и `commit:` в репозиторной копии держит
  `tool/docs_sync.py`: он сверяет их с `pubspec.yaml` и тегом и обновляет при
  `--write`, а в CI падает при расхождении. MR собирается из этой же копии —
  правка рецепта мимо скрипта снова разведёт их.
- **Changelog обязан лежать в коммите рецепта, а не просто в репозитории.**
  Тег указывает на коммит `release: v…`, и раньше в него не попадал
  `fastlane/metadata/android/en-US/changelogs/<versionCode>.txt` (коммит трогал
  только `pubspec.yaml` и `app_version.dart`) — на стороне fdroiddata «Что
  нового» было пустым. Теперь `ship.yml` шагом «Changelog для F-Droid»
  генерирует файл из тех же коммитов, что и заметки релиза, и коммитит его
  вместе с бампом; уже написанный автором файл не перетирается. Проверка:
  `git ls-tree -r --name-only <tag>` должен содержать `changelogs/<versionCode>.txt`.
- **Служебные коммиты в changelog не попадают.** Заметки релиза и fastlane-файл
  собираются из заголовков коммитов, и туда утекали «F-Droid: рецепт на тег…»,
  «docs(AGENTS): …», «ship: …» — пользователь в «Что нового» видел внутреннюю
  кухню. Фильтр вынесен в `tool/release_notes.sh` (отбрасывает префиксы
  F-Droid/fdroid/ship/release/Документация/Переименование и conventional
  docs/chore/ci/style/test/build/refactor), `ship.yml` гоняет его и для заметок,
  и для changelog. Покрыто `test/release_notes_test.dart`: он запускает скрипт
  на реальных заголовках и отдельно проверяет, что ни в одном уже лежащем
  changelog нет служебных пунктов. Правило: если коммит не меняет поведение
  приложения для пользователя — его заголовок не должен попадать в «Что нового».
- **Патчноут — это текст для человека, а не выжимка `git log`.** Требование
  постоянное: заметка читается как письмо — блоки «✨ Новое», «🫧 Плавнее и
  приятнее», «🛠️ Починили», пункт — законченная фраза, без `alarms_screen`,
  `SettingsService`, `.dart`, `R.drawable`, путей, версий вида `1.6.386+45462`
  и слов «полировка:», `feat`, `fix`. Заголовок коммита — речь для
  разработчика, поэтому из него заметка больше не собирается: **каждый коммит,
  который меняет поведение приложения, несёт в теле блок `Notes:`** с одной-
  двумя готовыми фразами для «Что нового»:

  ```
  Notes:
  - У ярлыка Ады новый значок: искра на белой подложке, её видно и на светлых обоях.
  - Чат Ады открывается поверх блокировки экрана.
  ```

  Эти строки печатаются в заметку как есть (`tool/notes_from_log.py` отдаёт их
  с `= `, `tool/release_notes.sh` не режет по правилам заголовков), поэтому
  фраза должна быть готовой: с глаголом или без, но целой и понятной человеку
  без контекста. Заголовок остаётся запасным путём: из него получается пункт
  только тогда, когда в нём нет техножаргона (латиница вне названий продукта,
  `drawable`, `dart`, `workflow`, `allowlist`, `линт`, `скрипт` и т. п.).
  Если такой пункт всё-таки отброшен, шаг заметок в `ship.yml` пишет
  `::warning::` с этим заголовком — это сигнал добавить `Notes:`.
  Потолок — 6 пунктов на блок, пункт — одна строка без «подробности» из тела
  коммита. Всё это делает `tool/release_notes.sh` (`scrub_code()`, `DANGLING`,
  `jargon_leak()`, `parts_of`, `LIMIT_PER_SECTION`) и покрыто
  `test/release_notes_test.dart`. Уже опубликованные заметки, которые
  собирались из заголовков (v1.6.390+45466 … v1.6.410+45486), переписаны
  руками — это образец, автогенератор к ним не применяется. SHA-256-хвост в теле релиза
  неприкосновенен. Одинаковых пунктов и одинаковых вводок между сборками быть
  не должно. Общей шапки и подписи у автогенератора нет: тело начинается
  сразу с первого блока и кончается последним пунктом (шаблонный хвост вроде
  «Ставится поверх: данные, вход и настройки остаются на месте» запрещён —
  `check_notes.py` его не пропускает). Служебные заголовки (`патчноут`,
  `заметк`, `workflow`, `ship.yml`, `ci:`, `скрипт`, `тест`) в заметку не
  попадают вовсе. Правило нарушено чаще всего тогда, когда коммит писался
  «для себя»: в v1.6.466–v1.6.472 в «Что нового» стояли строки
  «Плитка берёт единый R. drawable» и «Список дел в отчёте — дословно и в
  кавычках» — их пришлось переписать вручную.
- **Это правило — для любого текста, который пишет ИИ, а не только для
  патчноутов.** Всё, что читает человек (ответы Ады в чате, подсказки в
  приложении, заголовки коммитов, описания PR, заметки релиза), пишется так
  же: законченными человеческими фразами, по делу, без повторов одного и того
  же предложения в соседних текстах, без служебных слов и заголовков файлов.
  «Обновление и мелкие улучшения», «свежая сборка», «спасибо, что ты с нами»
  — запрещённые заглушки: если сказать нечего, текст не пишется вовсе.
- **Правило проверяется машиной, а не памятью.** `tool/check_notes.py` — тот
  же набор требований в виде скрипта: шаблонные фразы, подписи git
  (`Co-authored-by`, `Signed-off-by`), номера правок вида `(#97)`, имена
  веток, обрезанные фразы на `…`, слишком короткие и слишком длинные пункты,
  повтор вводки или пункта из прошлых сборок. `ship.yml` шагом «Проверка
  заметок» гоняет его ДО публикации и падает, если текст плохой: релиз не
  выйдет с кривой заметкой. Ручной запуск с `notes=…` проверяется так же.
  Раз в сутки `.github/workflows/notes-guard.yml` прогоняет проверку по всем
  живым релизам — если кто-то поправил тело мимо правил, обход краснеет.
  Покрыто `test/release_notes_test.dart` (живой текст проходит, шаблон с
  номером правки и подписью — нет).
- **Тег релиза должен указывать на коммит с тем же `version` в `pubspec.yaml`.**
  `UpdateCheckMode: Tags` берёт версию из последнего тега, поэтому рецепт и
  `CurrentVersion*` держим на версии, которая в этом теге действительно есть.
- **`fdroid rewritemeta` — жёсткий гейт CI.** В fdroiddata есть job
  `fdroid rewritemeta`, который переформатирует файл и требует НУЛЕВОЙ diff.
  Поэтому рецепт держать строго в каноническом виде: ключи верхнего уровня
  отсортированы (`AntiFeatures` идёт ПЕРВЫМ, затем `Categories`, `License`,
  `AuthorName`, `SourceCode`, `IssueTracker`, `Changelog`), `UpdateCheckMode`
  без кавычек, длинные строки автопереносятся с отступом. Проверить локально:
  `python3 -c "from fdroidserver import metadata,rewritemeta as rw;
  print(rw.proper_format(metadata.parse_metadata('metadata/com.wetcorp.agysha.yml')))"`
  — должно быть `True`.
- **`fdroid checkupdates --auto` тоже гейт.** Job прогоняет автообновление и
  падает, если появился diff. Значит `UpdateCheckData` и `AutoUpdateMode:
  Version` должны РЕАЛЬНО резолвить версию из тегов, а `CurrentVersion`/
  `CurrentVersionCode` — совпадать с последним тегом. Проверено на настоящих
  тегах: `Tags ^v[0-9.]+\+[0-9]+$` + `UpdateCheckData: pubspec.yaml|
  version:\s.+\+(\d+)|.|version:\s(.+)\+` дают актуальную версию из последнего тега.
- **`fdroid lint` — тоже гейт** (см. выше про категории: в пустом каталоге он
  ругается, потому что `config.yml` без `categories`). В клоне fdroiddata
  проходит без замечаний.
- **Скриншоты** рисуются из кода: `flutter test tool/screenshots/render_screenshots.dart`
  (в CI не гоняется). Складывает PNG в `fastlane/.../phoneScreenshots/`.
- **Готовый текст заявки** — в `docs/publishing-fdroid.md`, раздел «Готовый
  пакет подачи»: вариант A (RFP-issue в `fdroid/rfp`) и вариант B (сразу MR).
  Точный отправленный текст RFP лежит в `fdroid/rfp-issue-body.md`.
  Подача MR требует ЛИЧНОГО аккаунта GitLab (`wxstdo`): проектный токен-бот
  (`project_…_bot_…`, как в зеркале ниже) форк `fdroid/fdroiddata` создать не
  может — GitLab отвечает `409 Namespace is not valid` на форк и `403` на
  ветку/MR. Бот МОЖЕТ открыть issue в `fdroid/rfp` (заявка #4794; `403`
  только на удаление чужого issue — вместо удаления закрывать через
  `state_event=close`).
  Оба шага уже сделаны: RFP #4794 и MR fdroiddata!57343.
  Грабли подачи MR (проверено): (1) MR надо создавать через эндпоинт ФОРКА
  `POST /projects/<fork_id>/merge_requests` с `target_project_id=36528` —
  тот же POST в проект `36528` отдаёт `403`; (2) файл заливать по API
  (`POST /repository/files/...` с base64) — клонировать fdroiddata ради
  одного файла не нужно, репо огромный; (3) пайплайны в форке «падают» без
  джобов — раннеров нет, CI гоняет сторона F-Droid; (4) метку `New App`
  из-под непривилегированного аккаунта не поставить, её вешает мейнтейнер;
  (5) реальный шаблон MR — `.gitlab/merge_request_templates/Default.md`
  (не `New App.md`, такого файла в fdroiddata нет).
- **Зеркало на GitLab.** Репозиторий зеркалируется в приватный
  `https://gitlab.com/wxstdo/keramika` (тот же код, имя проекта осталось
  «keramika»). `main` там защищена от force-push: чтобы залить разошедшуюся
  историю, надо временно снять защиту (`DELETE /projects/:id/protected_branches/main`),
  сделать `git push --force`, затем вернуть её
  (`POST ... name=main&push_access_level=40&merge_access_level=40&allow_force_push=false`).
  Теги и ветки заливать обычным `git push gitlab --all` + `git push gitlab --tags`.

## Четвёртая тема «Новый год», варианты и обои стилей

- **Срок темы.** `lib/theme/new_year_keys.dart` держит последнюю дату
  (`31.01.2027` включительно). Доступность решает `SettingsService.
  isNewYearThemeAvailable(now:, unlocked:)`: в сезоне — всем, после срока —
  только при ручном возврате из «Уголка разработчика»
  (`newyear_theme_unlocked`, тумблер «Вернуть новогоднюю тему»). Тумблер
  живёт в `settings_dev_tools.dart`, его доступ наследуется от режима
  тестера: обычный пользователь раздел не видит.
- **Отключение не стирает настройки.** Выключение флага лишь убирает плитку:
  ключи обоев, варианта и эффектов остаются в prefs, поэтому повторное
  включение возвращает всё как было.
- **Новогоднего ВИДА у «IT-шника» нет.** Пользователь попросил убрать
  `ItshnikVariant.newYear` и тумблеры «Вид → Новый год»: остались `phosphor`,
  `magenta`, `frost`; праздничные слои (`_paintSnowflakes`, гирлянда,
  игрушки, сосульки, рамка из огоньков) удалены из `itshnik_overlay.dart`.
  Сохранённый `itshnik_variant = 'new_year'` читается как `frost` — без
  потери остальных настроек. Четвёртая тема «Новый год» (плитка стилей,
  `NewYearPalette`) при этом не тронута.
- **Варианты стилей.** У «Резидента» и «Cyber psychos» по три варианта
  (`standard`, `v1`, `v2`) в `settings_style_variants.dart`; `schemeFor`,
  шрифты и радиусы переключаются в `resident_theme.dart` / `cyber_theme.dart`,
  стандарт остаётся прежним.
- **Обои.** Свои статические и видеообои у каждого стиля
  (`style_wallpaper.dart`, `StyleWallpaperLayer`): файл копируется в
  приватную папку стиля, видео идёт через `video_player` с паузой в фоне.

## Ада: бесплатные провайдеры без ключа

Порядок цепочки — `Kilo → Pollinations → BlockRun → Cloudflare → AI Horde`
(OVHcloud и LLM7 выпилены 2026-11-29: у OVH на общем IP выжигается квота на
месяц, у LLM7 — суточная после десятка ответов). Замеры и грабли:

- **Kilo** `api.kilo.ai/api/gateway/chat/completions`: 12 моделей с `isFree`,
  ~200 запросов/час на IP. Набор меняется каждые 2 недели (в октябре были
  laguna/north-mini-code/dots-3, в ноябре их нет), поэтому список берётся из
  `/api/gateway/models` и кэшируется в prefs на 12 часов; каталог НИКОГДА не
  ждут в кадре ответа — на нём работает фолбэк `_kiloFallback`. `kilo-auto/free`
  роутит в `reflection/beam` и отвечает медленнее прямых моделей. `max_tokens`
  ниже ~800 → модели присылают пустой `content`, всё уходит в `reasoning`.
- **BlockRun** `blockrun.ai/api/v1`: восемь `nvidia/*` по цене 0 и без ключа.
  Свободная ёмкость общая: на занятую модель приходит 429 «Free model capacity
  exhausted» за 0.2 с, поэтому перебор дешёвый, а `nemotron-3.5-bolt` и
  `laguna-xs-2.1` отвечают чаще остальных. Шлюз подменяет модель сам —
  показывать надо `model` из ответа, а не запрошенную.
- **Pollinations** сейчас отдаёт `gpt-6-luna-classic` (видно в заголовке
  `x-model-used`), один ответ в 45 секунд на IP.
- **AI Horde** без `params.models` берёт случайную модель из пула (часто
  ролплей-«Скайфолл», 50 с). Пин `Qwen/Qwen3.8-Flash-Next` — 13 с.
- **Cloudflare** `wss://playground.ai.cloudflare.com/agents/playground/<uuid>
  ?_pk=<uuid>&model=@cf/...`: Workers AI без ключа и аккаунта, `gpt-oss-120b`
  отвечает за 3.5–4 с. Это НЕ публичный API, а WebSocket песочницы — канал
  неофициальный и может закрыться, поэтому он резервный. Протокол:
  `cf_agent_state` (model/system/temperature) → `cf_agent_use_chat_request`
  с телом внутри `init.body` → ответ склейкой событий AI SDK в
  `cf_agent_use_chat_response`; брать только `text-delta`
  (`parseCloudflarePlaygroundStream`, кадр может разрезать объект).
  `Origin` обязателен, ключей нет. Из моделей годится только `gpt-oss-120b`:
  `kimi-k2.6` путает «зарядку» с зарядкой телефона, `llama-4-scout` дублирует
  токены, `glm-4.7-flash` отвечает 18 с. `dart:io` (WebSocket) тут ничего не
  ломает: веб-сборки у приложения и так нет — `dart:io` стоит в
  `profile_screen.dart`, `home_screen.dart` и других экранах, dart2js их не
  соберёт.
- Murakumo (`api.murakumo.cloud`, keyless) сейчас отдаёт 502.

### Текст ответа: регистр и живая речь

- **`fixSentenceCase` + `modernizeRussian`** (`lib/services/ada_text.dart`) —
  конвейер ответа в `ai_guide_service` (санитайзер). Дефис и markdown-звёздочки
  ВНУТРИ строки не начинают фразу: раньше каждый дефис капитализировал
  следующую букву («что-То», «из-За»), а слово в *курсиве* становилось
  «*Курсив*». Маркер списка — только в начале строки и только через пробел;
  точка после одиночной буквы («т.е.», «т.д.») — сокращение, а не конец фразы.
- **Архаизмы заменяются словарём `adaArchaisms`** («ибо» → «потому что»,
  «весьма» → «очень», «надлежит» → «нужно»). Границы слова считаются вручную:
  `\b` в Dart-RegExp понимает только латиницу, и `\bибо\b` по-русски не
  находилось вовсе. Регистр первой буквы сохраняется, «колибри» не трогается.
- Промпт отдельным блоком требует живой современный русский (без канцелярита
  и староречи) и запрещает заглавные внутри слова.
- **Список дел в отчёте строим САМИ.** `adaMorningPlan` (`ai_guide_service_reports.dart`)
  собирает «Задачи: «Уборка», «Стрижка» и «30 объектов для тестов»» дословно,
  в кавычках, по три названия; выключенные будильники так и называются —
  «Будильники выключены: …». Модель пишет только 1–2 тёплые фразы и не
  перечисляет дела: она переписывала названия по-своему («Уборка И Стрижка»,
  «30 объектов Для Тестов»), и человек читал искажённые имена своих же дел.
- **`quoteKnownNames` + `lowerStrayCapitals`** — страховка, если модель всё же
  назвала дела: имена оборачиваются в «кавычки» дословно, а коротким служебным
  словам («и», «с», «для») внутри фразы возвращается строчная.
- **`splitGluedWords`** — склейки вроде «сегодняснова». Делит только когда обе
  половины есть в списках `adaGluedLeft`/`adaGluedRight` (плюс явные пары
  `adaGluedPairs`), поэтому «колибри» и «сегодняшний» не рвутся.
- **Ключ кэша отчётов — `_v2`.** Меняешь формат отчёта — поднимай версию в
  ключе (`ada_report_morning_v2_…`), иначе человек до конца дня видит старый
  текст из prefs.

### Модели не зашиты в код — они обновляются сами

`lib/services/ai_model_catalog.dart` держит два механизма, без которых этот
список мёртв через две недели:

- **Каталог** (`AiModelCatalog`). У каждого канала свой разбор ответа
  `/models`: Kilo — флаг `isFree`, BlockRun — `pricing.input/output == 0`
  плюс `available` (снятую ёмкость не берём), Pollinations — `tier:
  anonymous`, Horde — `/v2/status/models?type=text` с живыми воркерами.
  Список живёт в prefs 12 часов, обновляется в фоне (провал не повторяется
  чаще раза в 10 минут). **Провайдер никогда не ждёт каталог**: пока кэша
  нет, работает запасной перечень из кода, иначе первый же вопрос платил бы
  лишний сетевой запрос. Разборы (`parseKiloCatalog`, `parseBlockRun`,
  `parseHorde`, `parsePollinations`) — чистые функции, покрыты
  `test/ai_model_catalog_test.dart` на настоящих формах ответов.
- **Память о живучести** (`AiModelHealth`). Отвечавшая модель поднимается
  в начало перебора, упавшая пропускается 45 минут (`ai_ok_<провайдер>`,
  `ai_bad_<провайдер>`). Без неё мёртвая модель занимала бы первую попытку
  в каждом запросе. Если плохие все — перебор не пустеет: лучше попробовать
  «плохую», чем не ответить.
- **Horde не отдаёт мусор.** В его пуле есть ролплей-модели (`Skyfall`,
  `Stheno`, `Cydonia`) и огрызки на 0.6B: с промптом Ады первые уходят в
  персонажа, вторые не рассуждают. Отсев — список подстрок, затем порядок:
  закреплённая `Qwen3.8-Flash-Next` → сильные семейства → размер ≥ 7B →
  воркеры → очередь. Мелкие попадают в список, только если крупных меньше
  двух. Проверено живьём: за минуту пул менялся дважды, и порядок каждый раз
  подстраивался сам.
- Мёртвые/платные: OpenCode Zen (401), DDG duck.ai (JS-челлендж), Dahl
  (только браузер), Puter (платит пользователь), ZenMux, airforce, navy,
  Chutes, nano-gpt, Featherless, Venice, Hyperbolic.


## Память агента: держим её лёгкой

AGENTS.md читается в начале каждой беседы, поэтому он — не склад логов.
- Новый факт пишем только если он не выводится из кода: команды, инварианты,
  грабли, которые уже стоили часа отладки.
- Разовое («почему упал прогон 12 ноября») сюда не идёт — это в чат/лог.
- Повторы не плодим: расширяем существующий пункт вместо нового раздела.
- Если раздел разросся историей, оставляем правило и одну строку «почему»,
  остальное удаляем — история есть в `git log -p AGENTS.md`.

## Полировка: имя, журнал, музыка, поддержка

- **Смена имени в шапке — только фейд + сдвиг.** Внутренний `AnimatedSwitcher`
  заголовка раньше масштабировал текст (`ScaleTransition`), и при смене на
  «Classified»/обратно глифы расплывались. Масштаб убран, дети под
  `RepaintBoundary`. Внешняя замена на бейдж — стирание/набор по буквам
  (`TypingText`, см. выше), без масштаба и без смешивания двух слоёв.
- **Обновление «Что нового» не подменяет список скелетоном.** `_load` при
  pull-to-refresh оставляет старый список до прихода новых данных; ключ
  `ListView` постоянный (`changelog_list`), иначе `AnimatedSwitcher`
  кросс-фейдил два полных списка и страница «расплывалась».
- **Плашка «Как развивается приложение» — `PressScale`** с тем же 3D-наклоном
  и уменьшением, что у карточек релизов.
- **Пауза в музыке не должна теряться.** Пока грузится источник, плеер
  присылает `playing: false`; `_starting` игнорирует это переходное состояние,
  но тап по тому же треку в окне запуска теперь ЯВНО зовёт `pause()`.
  Две ловушки, которые уже ловили: (1) второй `_ramp` отменял таймер первого,
  не завершая его `Completer`, — `play()` висел, `_starting` не сбрасывался,
  и пауза не срабатывала вовсе; теперь `_fadeDone.complete(false)` и все
  `await` завершаются; (2) `_playGen` отменяет запоздавший `play()` после
  паузы, иначе трек зазвучал бы уже после нажатия. Уход в фон ставит музыку
  на паузу (`systemUiActive` — исключение для файл-пикера).
- **Поддержка:** в листе «Угостить кофе» четыре таблетки — Ozon, Boosty,
  T-Bank (`https://t.tb.ru/pm_short/53ESGCsaxMK`) и Telegram
  (`https://t.me/Larafut`). Лист `isScrollControlled` + `SingleChildScrollView`,
  чтобы четыре кнопки не выталкивали контент за экран.

## Диск: `tool/disk_guard.sh`

Рабочая папка живёт на 10 ГБ. Скрипт убирает мусор, не трогая сборку:
- `tool/disk_guard.sh` — разовая уборка при занятости ≥ 85% (`DISK_GUARD_PERCENT`);
- `--force` — убрать сразу; `--watch` — тихая проверка раз в 10 минут.
- Чистит `build/test_cache`, `build/unit_test_assets`, `/tmp/flutter_tools.*`,
  старые `/tmp/agysha_*.log` и профили chromium; лог — `/tmp/agysha_disk_guard.log`.
- Пока идёт `flutter test/build` или Gradle, уборка откладывается.
- `.gradle`, `.pub-cache` и SDK скрипт НЕ удаляет: они нужны локальным сборкам.

## Круг 22: дождь, ярлык Ады, шторка и выход ивента

- **Шумоподавление играет через `just_audio` с `LoopMode.one`.** На
  `audioplayers`/MediaPlayer петля перезапускалась с слышимой дыркой каждые
  20 с. Кроссфейд петли — equal-power (`sqrt(k)`/`sqrt(1-k)`), иначе два
  некоррелированных шумовых слоя дают провал до −3 дБ в середине; вход/выход
  громкости — по `t²` / `1-(1-t)²`, не линейно. Имя кэша `v3`: старый WAV не
  должен играть после правки. `handleAudioSessionActivation: false` — дождь
  не перетягивает фокус у будильника/музыки.
- **Кнопка «Обновить» в шторке в ЖИВОМ приложении.** `MainActivity.onNewIntent`
  обязан передать `actionId` в Dart методом `onNewNotificationAction` и **не
  удалять `payload`**: иначе плагин уведомлений получит пустой payload и
  нажатие молча ничего не сделает. Один тап приходит и колбэком плагина, и
  нативным каналом — `_handleNotificationTap` дедуплицирует `update` на 3 с,
  чтобы APK не качался дважды. «Позже» (`dismiss`) не показывает плашку.
- **Ярлык «Ада» на иконке.** `res/xml/shortcuts.xml` + meta-data
  `android.app.shortcuts` в `AndroidManifest.xml`; intent несёт
  `agysha_open_ada_chat=true` — тот же путь, что у пузыря Ады. `targetClass`
  и `targetPackage` хардкодятся под `com.wetcorp.agysha`, менять синхронно с
  package id.
- **Выход из окна ивента — один маршрут.** `NewYearEventBanner` обёрнут в
  `PopScope(canPop:false)`: системная кнопка «назад»/свайп-жест зовут
  `_close()`, как крестик, а не снимают роут кадром. На закрытии
  `_hatsCtrl.stop()`/`_open.stop()`, карточка под `RepaintBoundary`; каскад
  шапок стартует после `_open` (gate 1.0), а не на 60 %, и не конкурирует с
  последними кадрами входа. Штрихи `_HatPainter`/`_GiftPainter` кэшируются
  одним экземпляром: новые painter-объекты заставляли `CustomPaint`
  перерисовывать все 12 слотов каждый кадр волны.

## DND, автозапуск после ребута, профиль и опечатки Ады (2026-11)

- **«Не беспокоить» гасит звук клавиш.** `Dnd.isEnabled` читает нативный
  `isDndEnabled` (канал `com.wetcorp.agysha/dnd`, `currentInterruptionFilter
  != ALL`) с кэшем 350 мс; `KeySound.tap` не играет при DND. Вибрацию не
  трогаем. В `Sounds` асинхронную проверку не добавлять: тест таблетки
  раздела ждёт синхронный `SystemSound.play`, иначе клик «теряется».
- **BootReceiver только перепланирует будильники.** Никакого `launchApp` /
  `startActivity` после `BOOT_COMPLETED`/`MY_PACKAGE_REPLACED`: приложение
  само открывалось поверх рабочего стола. Нативная перепланировка уже
  достаточна; регресс — `test/boot_autostart_test.dart`.
- **Профиль открывается `profileRoute`**, а не полным `slideSideRoute`:
  симметричная проявка без движения большого слоя (выход особенно не
  должен «догоняться» слайдом). Регресс — `test/profile_route_test.dart`.
- **Опечатки Ады** (`сидю`, `прийду`, `сюды`, `щас`, `вобще`…) правятся
  `fixAdaTypos` в `ada_text.dart` после ответа модели; в промпте есть
  отдельный блок «ОРФОГРАФИЯ». Новую частую опечатку добавляем в `adaTypos`.

## Круг 23: старт, PIN, Ада

- **«Не знаю» про PIN — это «заблокировано».** `PinService.hasPinKnown`
  отличает «PIN нет» от «ещё не читали». Старт, сторож и возврат с экрана
  будильника берут `hasPinKnown ?? true`: иначе первый кадр успевает
  показать Home, а PIN приходит позже — тот самый «контент мелькнул до
  блокировки».
- **PIN поверх открытого приложения закрывает контент подложкой.**
  `lockRoute(..., coverContent: true)` кладёт `ColoredBox(surface)` под
  `FadeTransition`: Flutter снимает `opaque` на время перехода, и без
  подложки Home просвечивает все 340 мс.
- **Первый кадр — логотип, а не пустой фон.** `_BootBackdrop` рисует ту же
  плитку `assets/agysha.png`, что и сплэш: пока читаются настройки, человек
  видит бренд, а не «зависло на пустом экране».
- **Аватарки Ады — колода.** `AdaAvatarCycler` выдаёт каждый вариант один раз
  за круг и пропускает соседний с тем же значком; выбор «самого далёкого
  оттенка» прыгал между двумя вариантами через раз.
- **Тон Ады — по ПОСЛЕДНЕМУ сообщению.** `_styleSection` берёт грубость
  только из текущей реплики; тёплые слова и отрицания («ты не дурак»)
  отменяют её. Заготовок на оскорбления нет: текст пишет модель.
- **Побочные шаги чата — с таймаутами.** `bumpAdaStreak`, `_saveHistory` и
  снимок экрана ждутся 2–3 с; иначе «Сочиняю…» и `_busy` висят вечно.
- **Клавиатура чата сворачивается после отправки.** `_send` зовёт
  `_collapseKeyboard()` (и `unfocus` для системного IME), чтобы ответ не
  открывался под панелью. При повторе с плашки ошибки клавиатуру не трогаем.
