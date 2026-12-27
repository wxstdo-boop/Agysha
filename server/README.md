# Agysha wallet server

## Status

This is a self-hostable wallet backend foundation, **not a ready-to-use bank
integration**. It does not implement T-Bank's API or any other provider's
contract. Real deposits and payouts stay disabled until a provider is contracted
and its documented API is configured and tested.

The current store is one encrypted local JSON file and is intended for a single
server process. Do not run multiple replicas against the same file or treat it
as a production ledger for customer funds. A production launch needs a
transactional database, backup/restore drills, reconciliation, monitoring, and
a provider-specific integration reviewed against that provider's documentation.

## Configure a local instance

The server fails closed if the storage key is missing or malformed. Generate a
key once, store it in your deployment's secret manager, and back it up
separately from the encrypted database:

```bash
openssl rand -hex 32
```

Set the returned 64-character value as `AGYSHA_WALLET_STORAGE_KEY_HEX`. Never
commit it or send it in chat. Losing the key makes the wallet file
unrecoverable; changing it without a migration also prevents the server from
opening the file.

Example local startup (replace the placeholder in your shell; do not save a
real key in this file):

```bash
cd server
export AGYSHA_WALLET_STORAGE_KEY_HEX='<64 hex characters from your secret manager>'
go test ./...
go run .
```

The server listens on `:8080` by default. Put it behind HTTPS/TLS before exposing
it to devices. The app URL is supplied at Flutter build time as
`AGYSHA_WALLET_API_URL`:

```bash
flutter build apk --dart-define=AGYSHA_WALLET_API_URL=https://wallet.example
```

The Android release workflow accepts the public HTTPS base URL in the
`AGYSHA_WALLET_API_URL` repository variable. An empty value disables payments.
Keep provider credentials and the webhook secret exclusively on the server.
The wallet response includes `sbpConfigured` and `payoutConfigured` for the
respective server settings. SBP also requires the webhook secret. These flags
do not establish bank authorization. The app opens only HTTPS payment codes
under `qr.nspk.ru` and checks any supplied sum (kopecks) and currency (RUB).

## Operator-controlled wallet rules

Rules are set on the server in **integer kopecks**. Defaults are 50,000 RUB per
wallet, per top-up, per payout, and per UTC-day payout; the default minimum
payout is 1 RUB. The server enforces a hard 50,000 RUB ceiling: configuration
can make limits stricter, not raise that ceiling.

- `AGYSHA_WALLET_MAX_BALANCE_CENTS`
- `AGYSHA_WALLET_MAX_TOPUP_CENTS`
- `AGYSHA_WALLET_MIN_PAYOUT_CENTS`
- `AGYSHA_WALLET_MAX_PAYOUT_CENTS`
- `AGYSHA_WALLET_DAILY_PAYOUT_CENTS`

For example, `AGYSHA_WALLET_DAILY_PAYOUT_CENTS=1000000` sets a daily payout cap
of 10,000 RUB. Invalid values stop startup. These are product settings only;
they cannot override a bank/provider limit or applicable requirements.

## Environment variables

- `AGYSHA_WALLET_STORAGE_KEY_HEX` — required; 32-byte AES-GCM key encoded as 64 hex characters.
- `AGYSHA_WALLET_ADDR` — listen address; defaults to `:8080`.
- `AGYSHA_WALLET_DB` — encrypted store file; defaults to `./agysha-wallet.json`.
- `AGYSHA_BOT_TOKEN` — server-to-server bot authorization secret.
- `AGYSHA_WEBHOOK_SECRET` — HMAC-SHA256 signing secret for payment webhooks.
- `AGYSHA_SBP_API_URL` / `AGYSHA_SBP_API_TOKEN` — generic top-up adapter endpoint and secret.
- `AGYSHA_PAYOUT_API_URL` / `AGYSHA_PAYOUT_API_TOKEN` — generic payout adapter endpoint and secret.
- `AGYSHA_WALLET_MAX_BALANCE_CENTS`, `AGYSHA_WALLET_MAX_TOPUP_CENTS`,
  `AGYSHA_WALLET_MIN_PAYOUT_CENTS`, `AGYSHA_WALLET_MAX_PAYOUT_CENTS`,
  `AGYSHA_WALLET_DAILY_PAYOUT_CENTS` — operator rules described above.

Keep all secret values in the host's secret manager or protected environment,
never in Git, an APK, or a public issue. The encrypted file includes wallet
authentication tokens; the HTTP wallet response deliberately does not.

## Current generic adapter contract

These are the server's current assumed JSON shapes, **not T-Bank API
documentation**:

- Top-up: server POSTs `userId`, `amountCents`, and `idempotencyKey` with
  `Authorization: Bearer <token>`; it expects a 2xx response containing a
  non-empty `paymentUrl`.
- Payout: server POSTs `userId`, `amountCents`, `destination`, and
  `idempotencyKey` with bearer authorization. A 2xx is treated as accepted.
- Payment webhook: POST the original JSON body and
  `X-Agysha-Signature: sha256=<hex HMAC-SHA256 of the exact body>`. A paid event
  must contain `userId`, `amountCents`, `paymentId`, `idempotencyKey`, and
  `status: "paid"`. The server credits only a matching reserved top-up.

Do not point these variables at a real bank endpoint until an adapter is
implemented and checked against the provider's official sandbox contract.
Timeouts can leave an operation pending/held for reconciliation; the current
backend does not include an operator reconciliation console or a provider
status-query workflow.

## What is needed for a real launch

1. Select a bank/payment provider that contractually supports both incoming SBP
   payments and the desired outgoing transfers for your business/account type.
2. Complete the provider's onboarding and obtain its official sandbox docs,
   test credentials, webhook signing scheme, payout status/rejection callbacks,
   and idempotency rules. Do not paste credentials into chat.
3. Implement and test a provider-specific adapter, including status lookup,
   verified callbacks, refunds/rejections, duplicate delivery, and timeout
   reconciliation. The generic contract above is not sufficient for this.
4. Deploy behind HTTPS with secrets configured outside the repository. Before
   live use, add a transactional ledger/database, restricted backups, monitoring,
   and operational reconciliation.
5. Confirm legal, identity-verification, and dispute-handling obligations with
   the provider and a qualified adviser. “P2P-friendly” settings may customize
   your product limits but cannot bypass provider or legal controls.
6. Run sandbox end-to-end tests, then a small live test under the provider's
   process before enabling customer funds.

## Вывод TON или USDT с выплатой рублей

Выплаты в рублях требуют отдельного договора с провайдером, который поддерживает
источник средств, страну и банк получателя. Например, [тарифы ЮKassa](https://yookassa.ru/payouts/)
от 2,8% + 30 ₽ означают минимум 310 ₽ за выплату 10 000 ₽. Этот расчёт
не включает обмен и комиссию сети. ЮKassa здесь служит только ориентиром для
стоимости рублёвой части. Доступность выплат именно для криптообмена не подтверждена.

Для нулевой комиссии пользователю оператору нужно заранее оплатить расходы.
До подключения необходимо согласовать обмен и выплату на собственный счёт
получателя с провайдером, провести требуемые проверки клиента и определить бюджет.
До подписания показываем точную сумму списания, расходы сети, курс, сумму к зачислению
и срок действия предложения. Если бюджет исчерпан, предложение недоступно.
Каждый заказ получает один идентификатор для повторных запросов. После подтверждения
перевода в сети сервер отдельно сверяет статус выплаты у провайдера. Таймаут
не означает отказ и не разрешает отправить деньги второй раз. Для отказа
после обмена нужны согласованные условия возврата и сверка с выпиской.
