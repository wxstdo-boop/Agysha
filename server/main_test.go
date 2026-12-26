package main

import (
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"testing"
)

func TestLoadStoreStartsEmpty(t *testing.T) {
	path := filepath.Join(t.TempDir(), "wallet.json")
	s, err := loadStore(path)
	if err != nil {
		t.Fatal(err)
	}
	if len(s.Wallets) != 0 {
		t.Fatalf("expected empty store, got %d wallets", len(s.Wallets))
	}
}

func TestPayoutLimit(t *testing.T) {
	if maxPayoutCents != 5_000_000 {
		t.Fatalf("limit must be 50000 RUB: got %d cents", maxPayoutCents)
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
