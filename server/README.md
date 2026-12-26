# Agysha wallet server

Сервер хранит кошельки и ключи провайдера вне APK. Для продакшена нужна TLS-публикация и PostgreSQL/managed storage, но стартовый образ работает локально и в cheap VPS.

Переменные:

- `AGYSHA_WALLET_ADDR`, default `:8080`
- `AGYSHA_WALLET_DB`, default `./agysha-wallet.json`
- `AGYSHA_BOT_TOKEN`
- `AGYSHA_WEBHOOK_SECRET`
- `AGYSHA_PAYOUT_API_URL`
- `AGYSHA_PAYOUT_API_TOKEN`
- `AGYSHA_SBP_API_URL`
- `AGYSHA_SBP_API_TOKEN`

Запуск:

```bash
cd server
AGYSHA_BOT_TOKEN='...' \
AGYSHA_WEBHOOK_SECRET='...' \
AGYSHA_PAYOUT_API_URL='https://provider.example/payout' \
AGYSHA_PAYOUT_API_TOKEN='...' \
go run .
```
