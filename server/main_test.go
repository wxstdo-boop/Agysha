package main

import (
	"bytes"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"testing"
)

var testStorageKey = bytes.Repeat([]byte{0x42}, 32)

func TestLoadStoreStartsEmpty(t *testing.T) {
	path := filepath.Join(t.TempDir(), "wallet.json")
	s, err := loadStore(path, testStorageKey)
	if err != nil {
		t.Fatal(err)
	}
	if len(s.Wallets) != 0 {
		t.Fatalf("expected empty store, got %d wallets", len(s.Wallets))
	}
}

func TestStoreEncryptsAndPersistsWalletToken(t *testing.T) {
	path := filepath.Join(t.TempDir(), "wallet.json")
	s, err := loadStore(path, testStorageKey)
	if err != nil {
		t.Fatal(err)
	}
	s.Wallets["wallet-id"] = &wallet{
		ID: "wallet-id", Token: "secret-wallet-token",
		BalanceCents: 4200, Transactions: []transaction{},
		PendingTopUps: make(map[string]pendingTopUp),
	}
	if err := s.saveLocked(); err != nil {
		t.Fatal(err)
	}

	raw, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	if bytes.Contains(raw, []byte("secret-wallet-token")) {
		t.Fatal("wallet token leaked into the store file")
	}
	if !bytes.HasPrefix(raw, []byte(storeMagic)) {
		t.Fatal("encrypted store header is missing")
	}

	reloaded, err := loadStore(path, testStorageKey)
	if err != nil {
		t.Fatal(err)
	}
	if reloaded.Wallets["wallet-id"].Token != "secret-wallet-token" {
		t.Fatal("wallet token did not survive a server restart")
	}

	public, err := json.Marshal(walletResponse(
		reloaded.Wallets["wallet-id"],
		walletLimits{MaxBalanceCents: maxWalletBalanceCents},
	))
	if err != nil {
		t.Fatal(err)
	}
	if bytes.Contains(public, []byte("secret-wallet-token")) {
		t.Fatal("wallet token leaked through the public wallet response")
	}
}

func TestLoadStoreRejectsUnencryptedFile(t *testing.T) {
	path := filepath.Join(t.TempDir(), "wallet.json")
	if err := os.WriteFile(path, []byte(`{"wallets":{}}`), 0600); err != nil {
		t.Fatal(err)
	}
	if _, err := loadStore(path, testStorageKey); err == nil {
		t.Fatal("unencrypted wallet store was accepted")
	}
}

func TestPayoutLimit(t *testing.T) {
	if maxPayoutCents != 5_000_000 {
		t.Fatalf("limit must be 50000 RUB: got %d cents", maxPayoutCents)
	}
}

func TestCanCreditBalanceEnforcesWalletCap(t *testing.T) {
	tests := []struct {
		name        string
		balance     int64
		amount      int64
		shouldAllow bool
	}{
		{name: "credit up to cap", balance: 4_999_900, amount: 100, shouldAllow: true},
		{name: "credit above cap", balance: 4_999_900, amount: 101},
		{name: "already at cap", balance: 5_000_000, amount: 1},
		{name: "negative amount", balance: 0, amount: -1},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			if got := canCreditBalance(tt.balance, tt.amount, maxWalletBalanceCents); got != tt.shouldAllow {
				t.Fatalf("canCreditBalance(%d, %d) = %t, want %t",
					tt.balance, tt.amount, got, tt.shouldAllow)
			}
		})
	}
}

func TestPendingTopUpsReserveWalletCapacity(t *testing.T) {
	limits := walletLimits{MaxBalanceCents: 5_000_000, MaxTopUpCents: 5_000_000}
	w := &wallet{
		BalanceCents: 4_000_000,
		PendingTopUps: map[string]pendingTopUp{
			"pending": {AmountCents: 900_000},
		},
	}
	if canReserveTopUp(w, 200_000, limits) {
		t.Fatal("top-up exceeded balance cap after pending reservations")
	}
	if !canReserveTopUp(w, 100_000, limits) {
		t.Fatal("top-up that exactly fits the available balance was rejected")
	}
}

func TestWalletLimitsAreConfigurableButHardCapped(t *testing.T) {
	for _, name := range []string{
		"AGYSHA_WALLET_MAX_BALANCE_CENTS",
		"AGYSHA_WALLET_MAX_TOPUP_CENTS",
		"AGYSHA_WALLET_MIN_PAYOUT_CENTS",
		"AGYSHA_WALLET_MAX_PAYOUT_CENTS",
		"AGYSHA_WALLET_DAILY_PAYOUT_CENTS",
	} {
		t.Setenv(name, "")
	}
	t.Setenv("AGYSHA_WALLET_MAX_BALANCE_CENTS", "2500000")
	t.Setenv("AGYSHA_WALLET_DAILY_PAYOUT_CENTS", "1000000")
	limits, err := loadWalletLimits()
	if err != nil {
		t.Fatal(err)
	}
	if limits.MaxBalanceCents != 2_500_000 || limits.DailyPayoutCents != 1_000_000 {
		t.Fatalf("custom limits were not loaded: %+v", limits)
	}

	t.Setenv("AGYSHA_WALLET_MAX_BALANCE_CENTS", "5000001")
	if _, err := loadWalletLimits(); err == nil {
		t.Fatal("limit above the fixed 50000 RUB ceiling was accepted")
	}
}

func TestWebhookSignature(t *testing.T) {
	t.Setenv("AGYSHA_WEBHOOK_SECRET", "test-secret")
	body := []byte(`{"userId":"wallet","amountCents":100,"status":"paid","paymentId":"pay1"}`)
	macBody := hmacForTest(body)

	req := httptest.NewRequest(http.MethodPost, "/api/v1/webhook/payment", nil)
	req.Header.Set("X-Agysha-Signature", macBody)
	if !verifyWebhook(req, body) {
		t.Fatal("valid signature was rejected")
	}

	req.Header.Set("X-Agysha-Signature", "sha256=invalid")
	if verifyWebhook(req, body) {
		t.Fatal("invalid signature was accepted")
	}
}

func hmacForTest(body []byte) string {
	secret := os.Getenv("AGYSHA_WEBHOOK_SECRET")
	_ = secret
	// Keep test helper local so the test also documents the exact header format.
	h := hmac.New(sha256.New, []byte("test-secret"))
	_, _ = h.Write(body)
	return "sha256=" + hex.EncodeToString(h.Sum(nil))
}

func TestProviderReadiness(t *testing.T) {
	t.Setenv("AGYSHA_SBP_API_URL", "https://bank.example/qr")
	t.Setenv("AGYSHA_SBP_API_TOKEN", "test-token")
	t.Setenv("AGYSHA_WEBHOOK_SECRET", "")
	response := func() publicWallet { return walletResponse(&wallet{}, walletLimits{}) }
	if response().SBPConfigured {
		t.Fatal("missing webhook")
	}
	t.Setenv("AGYSHA_WEBHOOK_SECRET", "test-secret")
	if !response().SBPConfigured {
		t.Fatal("missing capability")
	}
	t.Setenv("AGYSHA_SBP_API_URL", "http://bank.example/qr")
	if response().SBPConfigured {
		t.Fatal("insecure provider")
	}
}
