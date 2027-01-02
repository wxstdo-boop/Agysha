# Состояние тестов

## Текущее состояние

CI (`.github/workflows/ci.yml`) гоняет те же команды на Flutter **3.50.1**,
ветка `main`:

```
flutter pub get --enforce-lockfile
flutter analyze                    →  No issues found!
flutter test --concurrency=1       →  All tests passed!
```

Цифры: тестов объявлено 1527, файлов тестов 275, файлов в lib/screens 59, в lib/services 83, в lib/widgets 98.

Прогон зелёный целиком, падений нет. Часть проверок помечена `skip` — это
ручные прогоны «Кузницы», которым нужны сеть и токен (`live_forge_test.dart`,
включаются переменной `FORGE_LIVE=1`), и тесты скрипта заметок, если в
окружении нет `bash`.

Для ручного запуска из корня проекта передайте токен через переменную
окружения `GITHUB_TOKEN`. Команда `bash tool/forge_live.sh question` запускает
вопрос по репозиторию с внешним ИИ. Используйте токен только для чтения.
Команда `bash tool/forge_live.sh all-with-draft-prs` запускает все три проверки.
Она требует прав на запись содержимого и создание PR в wxstdo-boop/Agysha.
Два сценария создают настоящие ветки и черновики PR и пытаются убрать их
после проверки. После сбоя проверьте, остались ли тестовые ветки и PR.

Строку с цифрами выше обновляет `tool/docs_sync.py --write`; в CI тот же
скрипт с `--check` падает, если она разошлась с кодом. Руками число тестов не
правится: объявления `test(` / `testWidgets(` считаются по файлам
`test/**/*.dart`, а итог `flutter test` бывает чуть больше, потому что часть
проверок объявлена в циклах и общих хелперах.

Эти же команды CI выполняет на каждый pull request и на каждый push в `main`,
поэтому состояние воспроизводимо на раннере GitHub: локальный SDK для проверки
не нужен.

## Что покрыто

| Область | Файлы |
|---|---|
| Логика привычек и стриков | `habit_streak_test`, `habit_first_streak_test`, `services_test` |
| Слой плавности | `page_transitions_test`, `smooth_typing_test`, `smooth_tooltip_test`, `section_pill_transition_test`, `section_pill_drag_test`, `chips_animation_test`, `volumetric_switch_test`, `rolling_counter_test` |
| Настройки и «убрать анимации» | `preferences_test` (переживают перезапуск, гасят вечные петли), `app_version_test` |
| Будильники и уведомления | `alarm_scheduler_test`, `notification_service_test`, `remind_all_chip_test` |
| ИИ-проводник Ада и «Кузница» | `services_test`, `forge_service_test`, `forge_screen_test`, `live_forge_test` (ручной, `skip`) |
| Данные и миграции | `json_file_test`, `migration_test` |
| Локализация и тексты | `translations_parity_test`, `exit_dialog_localization_test`, `wide_dash_test` |
| Экраны (смоук) | `smoke_test`, `nutrition_interactions_test`, `stats_stretch_test`, `task_shelves_test`, `developer_corner_screen_test`, `changelog_screen_test` |

## Скриншоты для каталогов

Отдельно от `test/` лежит генератор снимков —
`tool/screenshots/render_screenshots.dart`. Он монтирует реальные экраны в
точной теме приложения и рендерит PNG прямо в
`fastlane/metadata/android/en-US/images/phoneScreenshots/`, откуда их читают
F-Droid и IzzyOnDroid:

```bash
flutter test tool/screenshots/render_screenshots.dart
```

В README и документации снимки не публикуются — они живут только в
метаданных каталогов. Файл вынесен из `test/`, поэтому обычный `flutter test`
его не запускает.

## Проверки на устройстве

- Сборка APK и установка на реальный телефон
- Работа будильников после перезагрузки
- Оверлей Ады и его foreground-сервис
- Обновление из GitHub Releases
