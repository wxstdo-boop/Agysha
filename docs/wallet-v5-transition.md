# Wallet V4R2 / V5R1 transition

The graphical selector replaces the *center of the WalletScreen AppBar*, not the wallet's name or balance. The mainnet screen must continue showing V4 until the V5 repository, restore and transaction paths are verified. The selector is controlled by its parent; it cannot change the active wallet itself.

## Integration requirements

- Both accounts are on TON Mainnet. Separate address, balances, history, pending transactions and receipt subscriptions. Keep legacy V4 secure storage keys unchanged; scope new records, state and UI preferences to the version/address. Preserve recovery access to both and never delete or migrate keys during a UI switch. Preserve selection on restart, discard stale balance/quote responses when switching, and block switches while signing or verifying an uncertain broadcast.
- V5 wallet creation and recovery must be verified against official SDK and independent reference addresses on a disposable testnet wallet. No mainnet transfers should be part of CI. Recovery words stay offline, never in APIs, logs, screenshots or fixture files. Lock signing to account identity, chain and version, and revalidate the destination and fee at confirmation.
- Only enable V5 after receive, restore, normal send, and pending-status handling all pass. For migration, show an explicit source and destination, balances, fees and planned assets. No automatic movement of funds on update, recovery, or switching; require a separate confirmation per operation.
- Gasless is a separate capability: check supported commission jettons using the provider's current configuration. Show the real price/total before signing. Verify all returned actions, official token master, destination and relayer address against the user-approved quote. No extra actions, installs or key exports. If the relayer is unavailable, clearly offer standard TON fees instead of silently resubmitting. Preserve retry/unknown state by account and verify the actual transaction outcome before marking completed.
- Use the existing WalletScreen card and settings/receive/send sheets, not a second inconsistent layout. Maintain monochrome, stable digits with TiltLabel and reduce-motion behavior.

References: https://docs.ton.org/contracts/standard/wallets/interact ; https://docs.ton.org/contracts/standard/wallets/gasless ; https://docs.tonapi.io/tonapi/rest-api/gasless .

Implementation checkpoint: `ton_dart` 3.0.0 already exports `WalletV5R1`. The new read-only capability module derives the public V5 address for the requested chain and checks provider support by exact token master, without accepting secrets or authorizing messages. The SDK's `serializeV5` currently fills the expiry with all ones for `seqno == 0`; before enabling V5 signing, require and test a bounded initial-message lifetime. The relayer's config alone is not a trusted fee quote, and its testnet listing is not validation of a transfer.

### Gasless runtime preview

The V5 USDT send screen can request an exact principal/fee/relay quote and explicitly confirm it. The TonAPI estimate and submission use hexadecimal BOCs. Only the reviewed two-message plain fee schema is accepted; unsupported payloads fail closed, without TON fallback or POST retries. Submission uncertainty keeps the selected account's pending transfer locked; fee-only activity cannot establish principal success. V5 remains behind its preview gate. Actual provider compatibility and independent end-to-end testing are still required before release.

Independent local sandbox verification (2026-12-29): using @ton/ton and @ton/sandbox with disposable deterministic test keys and in-memory balances, the reference V5 contract accepted external seqno-zero deployment with a finite expiration and delivered the recipient payment; it also accepted a relayer-like signed internal request. Replay and expired requests did not produce recipient payments or advance seqno. The Dart order test includes the independently computed signed body hash for the finite-expiry initial message. These are execution/reference checks, not a live TonAPI gasless transfer or an install/restore test on a physical Android device.
