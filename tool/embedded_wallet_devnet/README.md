# MetaMask Embedded Wallets: изолированный Devnet-прототип

Это отдельное приложение для разработки, **не часть APK Agysha**. Оно не изменяет текущий кошелёк, его зависимости, Android minSdk, сборку F-Droid, СБП или баланс в рублях. Не предназначено для публикации.

Проверяем только Google-вход в Sapphire Devnet, восстановление и завершение сессии, публичный EVM-адрес и явно запрошенный тестовый баланс Ethereum Sepolia. Не реализованы переводы, подпись, обмен, покупка или пополнение, P2P, фиат, депозит/вывод, интеграция TalkBank и mainnet. Не отправляйте реальные средства на показанный адрес.

## Настройка
- В [официальной панели MetaMask](https://developer.metamask.io/) откройте отдельный Sapphire Devnet-проект с Google-входом. Убедитесь в праве пользоваться сервисом и его доступности.
- Публичный Client ID передаётся только как параметр локальной сборки. Если панель требует отдельный идентификатор Google auth connection, используйте его публичное значение.
- Для отдельного **Android debug-приложения** настройте callback/redirect URI `w3a://com.wetcorp.agysha_wallet_devnet` в панели. Это не redirect основного приложения.
- Не используйте mainnet Client ID, не передавайте пароль, seed, приватный ключ, секрет OAuth или значение CI-секретов. Не создавайте реальные аккаунты или отправления для проверки.
- Flutter 3.50.1 и Android API 26+; потребуется совместимый Android SDK и JDK 17. Локально проверено Flutter 3.50.1: зависимости разрешились, анализатор без замечаний, все 7 тестов с подставными данными прошли. Native SDK/Gradle и реальный OAuth callback пока не проверены.

## Изолированная локальная проверка
На машине с Flutter и Android SDK:
```sh
bash tool/embedded_wallet_devnet/prepare_android.sh /tmp/agysha-wallet-preview
cd /tmp/agysha-wallet-preview
flutter pub get --enforce-lockfile
flutter analyze
flutter test
# Локальная переменная DEVNET_CLIENT_ID — публичный ID отдельного тестового проекта.
flutter run --debug --dart-define="AGYSHA_DEMO_EMBEDDED_CLIENT_ID=$DEVNET_CLIENT_ID"
```
Опционально передайте `--dart-define=AGYSHA_DEMO_GOOGLE_CONNECTION_ID=<PUBLIC_CONNECTION_ID>`, если проект требует явного выбора Google-соединения. Не помещайте ID в файлы исходников/PR. Без Client ID приложение отключает вход. Используйте отдельное тестовое устройство/профиль, не аккаунт с реальными средствами.

Тесты с подставной сессией и HTTP-ответами проверяют вход, отсутствие автоматических запросов баланса, отклонение неверной сети/адреса, точность wei и очистку UI при выходе. RPC используется только по действию пользователя и передаёт публичный адрес провайдеру PublicNode Sepolia. Первым делом проверяется chain ID 11155111. Реальное приложение не хранит секреты; текущий SDK экспортирует EVM-ключ для вывода публичного адреса, и в образце ключ живёт только как локальное временное значение в адаптере. Dart String не гарантирует принудительное обнуление памяти, поэтому этот адаптер не готов к production. Перед продуктовой интеграцией необходим отдельный security review, проверка SDK/Gradle и реального устройства, оценка политики восстановления, подписи релизов, восстановления при ошибках, условий провайдера и требований пользователей.

Документация: [Flutter SDK](https://docs.metamask.io/embedded-wallets/sdk/flutter/), [SDK API](https://pub.dev/documentation/web3auth_flutter/latest/), [PublicNode Sepolia](https://ethereum.publicnode.com/?sepolia=).
