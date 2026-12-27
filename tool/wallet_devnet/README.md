# Agysha: MetaMask Devnet внутри приложения

Обычная сборка Agysha и F-Droid остаются без SDK MetaMask. Тестовый блок кошелька скрыт по умолчанию. Отдельная временная debug-сборка содержит тот же интерфейс Agysha с включаемым тестовым разделом. **Только Sapphire Devnet и Ethereum Sepolia, без реальных средств и операций.**

## Проверка на Android

На машине с Flutter 3.50.1, JDK 17 и Android SDK:
```sh
bash tool/wallet_devnet/prepare_app.sh /tmp/agysha-devnet-app
cd /tmp/agysha-devnet-app
flutter pub get --enforce-lockfile
flutter analyze
flutter test test/wallet_devnet_test.dart
# DEVNET_CLIENT_ID — значение публичного ID отдельного Devnet-проекта.
flutter run --debug --dart-define="AGYSHA_DEVNET_EMBEDDED_CLIENT_ID=$DEVNET_CLIENT_ID" --dart-define=AGYSHA_NO_SELF_UPDATE=true
```

В панели MetaMask Embedded Wallets настройте Google-вход на **Sapphire Devnet** и allowlist redirect `w3a://com.wetcorp.agysha.walletdevnet`. При необходимости дополнительно задайте `--dart-define="AGYSHA_DEVNET_GOOGLE_CONNECTION_ID=$DEVNET_GOOGLE_CONNECTION_ID"` (публичный идентификатор соединения). Не используйте основной кошелёк, mainnet Client ID, пароли, закрытые ключи OAuth/seed-фразу. Не отправляйте реальные средства на адрес из тестового блока. Учётные данные не включаются в репозиторий или CI.

Сборка создаётся через git archive в новую папку вне рабочей копии. В неё не попадает локальная история, профиль устройства, ключ подписи или незакоммиченные файлы. Отдельный package ID `com.wetcorp.agysha.walletdevnet` устанавливается рядом с Agysha, не заменяя её. API рублёвого кошелька и нативное автообновление отключены в этой копии. Android accessibility-сервис чтения экрана удалён, чтобы не считывать экран авторизации. Release-вариант отключён в Gradle; адаптер работает только в debug. Минимальный Android API 26 и совместимый legacy Kotlin plugin для web3auth_flutter 8.1.0 используются только в тестовой копии. Не предоставляйте разрешение системного чтения экрана другим приложениям при входе.

Зависимости тестового варианта закреплены отдельным lockfile; если текущий production pubspec или его локальные пакеты изменились, проверка должна завершиться ошибкой и lockfile обновляется отдельно после тестирования. Никаких переводов, обменов, оплаты, P2P, подключения TalkBank или рублёвого/реального баланса. При нажатии «Проверить тестовый баланс» только публичный адрес передаётся PublicNode Sepolia (с проверкой сети). SDK Google/MetaMask получает данные входа и может использовать собственную телеметрию, пользователь сам инициирует авторизацию. Адаптер временно выводит публичный адрес в памяти из SDK-ключа, не передаёт ключ в UI, логи, хранилище или сеть; Dart String не гарантирует принудительное обнуление памяти, перед production требуется аудит безопасности.

Документация: [Flutter SDK](https://docs.metamask.io/embedded-wallets/sdk/flutter/).

