package main

import (
	"context"
	"crypto/aes"
	"crypto/cipher"
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log"
	"net/http"
	"net/url"
	"os"
	"strconv"
	"strings"
	"sync"
	"time"
)

const maxPayoutCents int64 = 50_000_00
const maxWalletBalanceCents int64 = 50_000_00
const storeMagic = "AGW1"

type walletLimits struct {
	MaxBalanceCents  int64
	MaxTopUpCents    int64
	MinPayoutCents   int64
	MaxPayoutCents   int64
	DailyPayoutCents int64
}

func canCreditBalance(balanceCents, amountCents, limitCents int64) bool {
	return amountCents > 0 &&
		amountCents <= limitCents &&
		balanceCents >= 0 &&
		balanceCents <= limitCents-amountCents
}

func loadWalletLimits() (walletLimits, error) {
	read := func(name string, fallback int64) (int64, error) {
		value := strings.TrimSpace(os.Getenv(name))
		if value == "" {
			return fallback, nil
		}
		parsed, err := strconv.ParseInt(value, 10, 64)
		if err != nil {
			return 0, fmt.Errorf("%s must be an integer number of cents", name)
		}
		return parsed, nil
	}
	limits := walletLimits{}
	var err error
	if limits.MaxBalanceCents, err = read("AGYSHA_WALLET_MAX_BALANCE_CENTS", maxWalletBalanceCents); err != nil {
		return limits, err
	}
	if limits.MaxTopUpCents, err = read("AGYSHA_WALLET_MAX_TOPUP_CENTS", maxPayoutCents); err != nil {
		return limits, err
	}
	if limits.MinPayoutCents, err = read("AGYSHA_WALLET_MIN_PAYOUT_CENTS", 100); err != nil {
		return limits, err
	}
	if limits.MaxPayoutCents, err = read("AGYSHA_WALLET_MAX_PAYOUT_CENTS", maxPayoutCents); err != nil {
		return limits, err
	}
	if limits.DailyPayoutCents, err = read("AGYSHA_WALLET_DAILY_PAYOUT_CENTS", maxPayoutCents); err != nil {
		return limits, err
	}
	if limits.MaxBalanceCents <= 0 || limits.MaxBalanceCents > maxWalletBalanceCents ||
		limits.MaxTopUpCents <= 0 || limits.MaxTopUpCents > maxPayoutCents ||
		limits.MinPayoutCents <= 0 || limits.MinPayoutCents > limits.MaxPayoutCents ||
		limits.MaxPayoutCents <= 0 || limits.MaxPayoutCents > maxPayoutCents ||
		limits.DailyPayoutCents <= 0 || limits.DailyPayoutCents > maxPayoutCents {
		return limits, errors.New("wallet limits must be positive and cannot exceed 50000 RUB")
	}
	return limits, nil
}

func pendingTopUpTotal(w *wallet) int64 {
	var total int64
	for _, pending := range w.PendingTopUps {
		total += pending.AmountCents
	}
	return total
}

func canReserveTopUp(w *wallet, amountCents int64, limits walletLimits) bool {
	if amountCents <= 0 || amountCents > limits.MaxTopUpCents {
		return false
	}
	reserved := pendingTopUpTotal(w)
	if reserved > limits.MaxBalanceCents-w.BalanceCents {
		return false
	}
	return canCreditBalance(w.BalanceCents+reserved, amountCents, limits.MaxBalanceCents)
}

func pendingPayoutTotal(w *wallet) int64 {
	var total int64
	for _, tx := range w.Transactions {
		if tx.Type == "payout" && tx.Status == "pending" {
			total += -tx.Amount
		}
	}
	return total
}

func validIdempotencyKey(value string) bool {
	return value != "" && len(value) <= 128
}

var providerClient = &http.Client{
	CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse },
}

func sbpConfigured() bool {
	return providerConfigured("AGYSHA_SBP") && os.Getenv("AGYSHA_WEBHOOK_SECRET") != ""
}

func providerConfigured(prefix string) bool {
	endpoint, err := url.Parse(os.Getenv(prefix + "_API_URL"))
	return err == nil && endpoint.Scheme == "https" && endpoint.Hostname() != "" &&
		endpoint.User == nil && endpoint.Fragment == "" && strings.TrimSpace(os.Getenv(prefix+"_API_TOKEN")) != ""
}

func walletResponse(w *wallet, limits walletLimits) publicWallet {
	return publicWallet{
		SBPConfigured:    sbpConfigured(),
		PayoutConfigured: providerConfigured("AGYSHA_PAYOUT"),
		ID:               w.ID,
		BalanceCents:     w.BalanceCents,
		Transactions:     append([]transaction(nil), w.Transactions...),
		PayoutTodayCents: w.PayoutToday,
		MaxBalanceCents:  limits.MaxBalanceCents,
		MaxTopUpCents:    limits.MaxTopUpCents,
		MinPayoutCents:   limits.MinPayoutCents,
		MaxPayoutCents:   limits.MaxPayoutCents,
		DailyPayoutCents: limits.DailyPayoutCents,
	}
}

type transaction struct {
	ID             string `json:"id"`
	IdempotencyKey string `json:"idempotencyKey,omitempty"`
	Type           string `json:"type"`
	Amount         int64  `json:"amountCents"`
	Recipient      string `json:"recipient,omitempty"`
	PaymentURL     string `json:"paymentUrl,omitempty"`
	Status         string `json:"status"`
	CreatedAt      string `json:"createdAt"`
}

type wallet struct {
	ID            string                  `json:"id"`
	Token         string                  `json:"token"`
	BalanceCents  int64                   `json:"balanceCents"`
	Transactions  []transaction           `json:"transactions"`
	PayoutToday   int64                   `json:"payoutTodayCents"`
	PayoutDay     string                  `json:"payoutDay"`
	PendingTopUps map[string]pendingTopUp `json:"pendingTopUps,omitempty"`
}

type pendingTopUp struct {
	AmountCents int64  `json:"amountCents"`
	PaymentURL  string `json:"paymentUrl,omitempty"`
	CreatedAt   string `json:"createdAt"`
}

type store struct {
	mu         sync.Mutex
	path       string
	storageKey []byte
	Wallets    map[string]*wallet `json:"wallets"`
}

type publicWallet struct {
	SBPConfigured    bool          `json:"sbpConfigured"`
	PayoutConfigured bool          `json:"payoutConfigured"`
	ID               string        `json:"id"`
	BalanceCents     int64         `json:"balanceCents"`
	Transactions     []transaction `json:"transactions"`
	PayoutTodayCents int64         `json:"payoutTodayCents"`
	MaxBalanceCents  int64         `json:"maxBalanceCents"`
	MaxTopUpCents    int64         `json:"maxTopUpCents"`
	MinPayoutCents   int64         `json:"minPayoutCents"`
	MaxPayoutCents   int64         `json:"maxPayoutCents"`
	DailyPayoutCents int64         `json:"dailyPayoutCents"`
}

type payoutRequest struct {
	UserID      string `json:"userId"`
	AmountCents int64  `json:"amountCents"`
	Destination string `json:"destination"`
	Idempotency string `json:"idempotencyKey"`
}

type paymentWebhook struct {
	UserID      string `json:"userId"`
	AmountCents int64  `json:"amountCents"`
	PaymentID   string `json:"paymentId"`
	Idempotency string `json:"idempotencyKey"`
	Status      string `json:"status"`
}

func randomHex(n int) (string, error) {
	b := make([]byte, n)
	if _, err := rand.Read(b); err != nil {
		return "", err
	}
	return hex.EncodeToString(b), nil
}

func loadStore(path string, key []byte) (*store, error) {
	if len(key) != 32 {
		return nil, errors.New("wallet storage key must be 32 bytes")
	}
	s := &store{
		path:       path,
		storageKey: append([]byte(nil), key...),
		Wallets:    make(map[string]*wallet),
	}
	raw, err := os.ReadFile(path)
	if errors.Is(err, os.ErrNotExist) {
		return s, nil
	}
	if err != nil {
		return nil, err
	}
	block, err := aes.NewCipher(s.storageKey)
	if err != nil {
		return nil, err
	}
	gcm, err := cipher.NewGCM(block)
	if err != nil {
		return nil, err
	}
	if len(raw) < len(storeMagic)+gcm.NonceSize() ||
		string(raw[:len(storeMagic)]) != storeMagic {
		return nil, errors.New("wallet store is not encrypted; migrate it explicitly")
	}
	nonceStart := len(storeMagic)
	nonceEnd := nonceStart + gcm.NonceSize()
	plain, err := gcm.Open(nil, raw[nonceStart:nonceEnd], raw[nonceEnd:], []byte(storeMagic))
	if err != nil {
		return nil, errors.New("wallet store decryption failed")
	}
	var persisted struct {
		Wallets map[string]*wallet `json:"wallets"`
	}
	if err := json.Unmarshal(plain, &persisted); err != nil {
		return nil, err
	}
	s.Wallets = persisted.Wallets
	if s.Wallets == nil {
		s.Wallets = make(map[string]*wallet)
	}
	for _, w := range s.Wallets {
		if w.PendingTopUps == nil {
			w.PendingTopUps = make(map[string]pendingTopUp)
		}
	}
	return s, nil
}

func (s *store) saveLocked() error {
	raw, err := json.Marshal(struct {
		Wallets map[string]*wallet `json:"wallets"`
	}{Wallets: s.Wallets})
	if err != nil {
		return err
	}
	block, err := aes.NewCipher(s.storageKey)
	if err != nil {
		return err
	}
	gcm, err := cipher.NewGCM(block)
	if err != nil {
		return err
	}
	nonce := make([]byte, gcm.NonceSize())
	if _, err := rand.Read(nonce); err != nil {
		return err
	}
	encrypted := append([]byte(storeMagic), nonce...)
	encrypted = gcm.Seal(encrypted, nonce, raw, []byte(storeMagic))
	tmp := s.path + ".tmp"
	file, err := os.OpenFile(tmp, os.O_CREATE|os.O_TRUNC|os.O_WRONLY, 0600)
	if err != nil {
		return err
	}
	if err := file.Chmod(0600); err != nil {
		_ = file.Close()
		return err
	}
	if _, err := file.Write(encrypted); err != nil {
		_ = file.Close()
		return err
	}
	if err := file.Sync(); err != nil {
		_ = file.Close()
		return err
	}
	if err := file.Close(); err != nil {
		return err
	}
	if err := os.Rename(tmp, s.path); err != nil {
		return err
	}
	return nil
}

func writeJSON(w http.ResponseWriter, status int, value any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(value)
}

func cors(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Access-Control-Allow-Origin", "*")
		w.Header().Set("Access-Control-Allow-Headers", "Authorization, Content-Type")
		w.Header().Set("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
		if r.Method == http.MethodOptions {
			w.WriteHeader(http.StatusNoContent)
			return
		}
		next.ServeHTTP(w, r)
	})
}

func authWallet(s *store, r *http.Request) (*wallet, bool) {
	userID := r.Header.Get("X-Wallet-User")
	token := r.Header.Get("X-Wallet-Token")
	if userID == "" || token == "" {
		return nil, false
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	w := s.Wallets[userID]
	if w == nil || subtle.ConstantTimeCompare([]byte(w.Token), []byte(token)) != 1 {
		return nil, false
	}
	return w, true
}

func authBot(r *http.Request) bool {
	token := os.Getenv("AGYSHA_BOT_TOKEN")
	return token != "" && r.Header.Get("Authorization") == "Bearer "+token
}

func verifyWebhook(r *http.Request, body []byte) bool {
	secret := os.Getenv("AGYSHA_WEBHOOK_SECRET")
	signature := r.Header.Get("X-Agysha-Signature")
	if secret == "" || signature == "" {
		return false
	}
	mac := hmac.New(sha256.New, []byte(secret))
	_, _ = mac.Write(body)
	expected := "sha256=" + hex.EncodeToString(mac.Sum(nil))
	return hmac.Equal([]byte(expected), []byte(signature))
}

func main() {
	storageKey, err := hex.DecodeString(os.Getenv("AGYSHA_WALLET_STORAGE_KEY_HEX"))
	if err != nil || len(storageKey) != 32 {
		log.Fatal("AGYSHA_WALLET_STORAGE_KEY_HEX must be set to 64 hex characters")
	}
	limits, err := loadWalletLimits()
	if err != nil {
		log.Fatal(err)
	}
	storePath := os.Getenv("AGYSHA_WALLET_DB")
	if storePath == "" {
		storePath = "./agysha-wallet.json"
	}
	s, err := loadStore(storePath, storageKey)
	if err != nil {
		log.Fatal(err)
	}

	mux := http.NewServeMux()

	mux.HandleFunc("/health", func(w http.ResponseWriter, r *http.Request) {
		writeJSON(w, http.StatusOK, map[string]bool{"ok": true})
	})

	mux.HandleFunc("/api/v1/wallet/register", func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost {
			writeJSON(w, http.StatusMethodNotAllowed, map[string]string{"error": "method_not_allowed"})
			return
		}
		id, err := randomHex(16)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "internal"})
			return
		}
		token, err := randomHex(32)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "internal"})
			return
		}
		s.mu.Lock()
		s.Wallets[id] = &wallet{
			ID:            id,
			Token:         token,
			Transactions:  []transaction{},
			PendingTopUps: make(map[string]pendingTopUp),
		}
		err = s.saveLocked()
		s.mu.Unlock()
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "storage"})
			return
		}
		writeJSON(w, http.StatusCreated, map[string]string{"userId": id, "token": token})
	})

	mux.HandleFunc("/api/v1/wallet", func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet {
			writeJSON(w, http.StatusMethodNotAllowed, map[string]string{"error": "method_not_allowed"})
			return
		}
		wallet, ok := authWallet(s, r)
		if !ok {
			writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "unauthorized"})
			return
		}
		s.mu.Lock()
		snapshot := walletResponse(wallet, limits)
		s.mu.Unlock()
		writeJSON(w, http.StatusOK, snapshot)
	})

	mux.HandleFunc("/api/v1/wallet/payout", func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost {
			writeJSON(w, http.StatusMethodNotAllowed, map[string]string{"error": "method_not_allowed"})
			return
		}
		wallet, ok := authWallet(s, r)
		if !ok {
			writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "unauthorized"})
			return
		}
		var req struct {
			AmountCents int64  `json:"amountCents"`
			Destination string `json:"destination"`
			Idempotency string `json:"idempotencyKey"`
		}
		if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid_json"})
			return
		}
		if req.AmountCents < limits.MinPayoutCents || req.AmountCents > limits.MaxPayoutCents {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "payout_amount_out_of_range"})
			return
		}
		if strings.TrimSpace(req.Destination) == "" {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "destination_required"})
			return
		}
		if !validIdempotencyKey(req.Idempotency) {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "idempotency_required"})
			return
		}
		providerURL := os.Getenv("AGYSHA_PAYOUT_API_URL")
		providerToken := os.Getenv("AGYSHA_PAYOUT_API_TOKEN")
		if !providerConfigured("AGYSHA_PAYOUT") {
			writeJSON(w, http.StatusServiceUnavailable, map[string]string{
				"error": "provider_not_configured",
			})
			return
		}

		s.mu.Lock()
		today := time.Now().UTC().Format("2006-01-02")
		for _, existing := range wallet.Transactions {
			if existing.ID == req.Idempotency {
				s.mu.Unlock()
				writeJSON(w, http.StatusOK, existing)
				return
			}
		}
		if wallet.PayoutDay != today {
			wallet.PayoutDay = today
			wallet.PayoutToday = 0
		}
		if wallet.PayoutToday+req.AmountCents > limits.DailyPayoutCents {
			s.mu.Unlock()
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "daily_payout_limit"})
			return
		}
		if wallet.BalanceCents < req.AmountCents {
			s.mu.Unlock()
			writeJSON(w, http.StatusConflict, map[string]string{"error": "insufficient_funds"})
			return
		}
		wallet.BalanceCents -= req.AmountCents
		wallet.PayoutToday += req.AmountCents
		tx := transaction{
			ID: req.Idempotency, Type: "payout",
			Amount: -req.AmountCents, Recipient: req.Destination,
			Status: "pending", CreatedAt: time.Now().UTC().Format(time.RFC3339),
		}
		wallet.Transactions = append([]transaction{tx}, wallet.Transactions...)
		err = s.saveLocked()
		s.mu.Unlock()
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "storage"})
			return
		}

		ctx, cancel := context.WithTimeout(r.Context(), 15*time.Second)
		defer cancel()
		payload, _ := json.Marshal(map[string]any{
			"userId": wallet.ID, "amountCents": req.AmountCents,
			"destination": req.Destination, "idempotencyKey": req.Idempotency,
		})
		httpReq, err := http.NewRequestWithContext(
			ctx,
			http.MethodPost,
			providerURL,
			strings.NewReader(string(payload)),
		)
		if err != nil {
			writeJSON(w, http.StatusBadGateway, map[string]string{"error": "invalid_provider_url"})
			return
		}
		httpReq.Header.Set("Authorization", "Bearer "+providerToken)
		httpReq.Header.Set("Content-Type", "application/json")
		resp, err := providerClient.Do(httpReq)
		if err != nil {
			s.mu.Lock()
			for i := range wallet.Transactions {
				if wallet.Transactions[i].ID == req.Idempotency {
					wallet.Transactions[i].Status = "provider_status_unknown"
				}
			}
			saveErr := s.saveLocked()
			s.mu.Unlock()
			if saveErr != nil {
				writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "storage"})
				return
			}
			writeJSON(w, http.StatusBadGateway, map[string]string{"error": "provider_unavailable"})
			return
		}
		defer resp.Body.Close()
		_, _ = io.Copy(io.Discard, resp.Body)
		if resp.StatusCode < 200 || resp.StatusCode >= 300 {
			s.mu.Lock()
			wallet.BalanceCents += req.AmountCents
			wallet.PayoutToday -= req.AmountCents
			for i := range wallet.Transactions {
				if wallet.Transactions[i].ID == req.Idempotency {
					wallet.Transactions[i].Status = "provider_rejected"
				}
			}
			saveErr := s.saveLocked()
			s.mu.Unlock()
			if saveErr != nil {
				writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "storage"})
				return
			}
			writeJSON(w, http.StatusBadGateway, map[string]string{"error": "provider_rejected"})
			return
		}
		writeJSON(w, http.StatusAccepted, tx)
	})

	mux.HandleFunc("/api/v1/wallet/topup", func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost {
			writeJSON(w, http.StatusMethodNotAllowed, map[string]string{"error": "method_not_allowed"})
			return
		}
		wallet, ok := authWallet(s, r)
		if !ok {
			writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "unauthorized"})
			return
		}
		var req struct {
			AmountCents int64  `json:"amountCents"`
			Idempotency string `json:"idempotencyKey"`
		}
		if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid_json"})
			return
		}
		if req.AmountCents <= 0 || req.AmountCents > limits.MaxTopUpCents {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "topup_amount_out_of_range"})
			return
		}
		if !validIdempotencyKey(req.Idempotency) {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "idempotency_required"})
			return
		}
		providerURL := os.Getenv("AGYSHA_SBP_API_URL")
		providerToken := os.Getenv("AGYSHA_SBP_API_TOKEN")
		if !sbpConfigured() {
			writeJSON(w, http.StatusServiceUnavailable, map[string]string{
				"error": "sbp_not_configured",
			})
			return
		}
		s.mu.Lock()
		for _, tx := range wallet.Transactions {
			if tx.IdempotencyKey == req.Idempotency {
				s.mu.Unlock()
				writeJSON(w, http.StatusOK, map[string]string{
					"paymentUrl": tx.PaymentURL,
					"status":     tx.Status,
				})
				return
			}
		}
		if pending, exists := wallet.PendingTopUps[req.Idempotency]; exists {
			if pending.AmountCents != req.AmountCents {
				s.mu.Unlock()
				writeJSON(w, http.StatusConflict, map[string]string{"error": "idempotency_conflict"})
				return
			}
			if pending.PaymentURL != "" {
				s.mu.Unlock()
				writeJSON(w, http.StatusOK, map[string]string{"paymentUrl": pending.PaymentURL})
				return
			}
			s.mu.Unlock()
			writeJSON(w, http.StatusConflict, map[string]string{"error": "payment_status_unknown"})
			return
		}
		if !canReserveTopUp(wallet, req.AmountCents, limits) {
			s.mu.Unlock()
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "wallet_balance_limit_50000_rub"})
			return
		}
		wallet.PendingTopUps[req.Idempotency] = pendingTopUp{
			AmountCents: req.AmountCents,
			CreatedAt:   time.Now().UTC().Format(time.RFC3339),
		}
		if err := s.saveLocked(); err != nil {
			delete(wallet.PendingTopUps, req.Idempotency)
			s.mu.Unlock()
			writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "storage"})
			return
		}
		s.mu.Unlock()

		payload, _ := json.Marshal(map[string]any{
			"userId":         wallet.ID,
			"amountCents":    req.AmountCents,
			"idempotencyKey": req.Idempotency,
		})
		ctx, cancel := context.WithTimeout(r.Context(), 15*time.Second)
		defer cancel()
		httpReq, err := http.NewRequestWithContext(
			ctx,
			http.MethodPost,
			providerURL,
			strings.NewReader(string(payload)),
		)
		if err != nil {
			writeJSON(w, http.StatusBadGateway, map[string]string{"error": "provider_unavailable"})
			return
		}
		httpReq.Header.Set("Authorization", "Bearer "+providerToken)
		httpReq.Header.Set("Content-Type", "application/json")
		resp, err := providerClient.Do(httpReq)
		if err != nil {
			writeJSON(w, http.StatusBadGateway, map[string]string{"error": "provider_unavailable"})
			return
		}
		defer resp.Body.Close()
		body, _ := io.ReadAll(io.LimitReader(resp.Body, 1<<20))
		if resp.StatusCode < 200 || resp.StatusCode >= 300 {
			s.mu.Lock()
			delete(wallet.PendingTopUps, req.Idempotency)
			saveErr := s.saveLocked()
			s.mu.Unlock()
			if saveErr != nil {
				writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "storage"})
				return
			}
			writeJSON(w, http.StatusBadGateway, map[string]string{"error": "provider_rejected"})
			return
		}
		var providerResponse struct {
			PaymentURL string `json:"paymentUrl"`
		}
		if err := json.Unmarshal(body, &providerResponse); err != nil ||
			strings.TrimSpace(providerResponse.PaymentURL) == "" {
			writeJSON(w, http.StatusBadGateway, map[string]string{"error": "invalid_provider_response"})
			return
		}
		s.mu.Lock()
		pending := wallet.PendingTopUps[req.Idempotency]
		pending.PaymentURL = providerResponse.PaymentURL
		wallet.PendingTopUps[req.Idempotency] = pending
		err = s.saveLocked()
		s.mu.Unlock()
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "storage"})
			return
		}
		writeJSON(w, http.StatusOK, map[string]string{
			"paymentUrl": providerResponse.PaymentURL,
		})
	})

	mux.HandleFunc("/api/v1/webhook/payment", func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost {
			writeJSON(w, http.StatusMethodNotAllowed, map[string]string{"error": "method_not_allowed"})
			return
		}
		body, err := io.ReadAll(io.LimitReader(r.Body, 1<<20))
		if err != nil || !verifyWebhook(r, body) {
			writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "invalid_signature"})
			return
		}
		var event paymentWebhook
		if err := json.Unmarshal(body, &event); err != nil ||
			event.UserID == "" || event.AmountCents <= 0 ||
			event.PaymentID == "" || !validIdempotencyKey(event.Idempotency) ||
			event.Status != "paid" {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid_event"})
			return
		}
		s.mu.Lock()
		wallet := s.Wallets[event.UserID]
		if wallet == nil {
			s.mu.Unlock()
			writeJSON(w, http.StatusNotFound, map[string]string{"error": "wallet_not_found"})
			return
		}
		for _, tx := range wallet.Transactions {
			if tx.ID == event.PaymentID {
				s.mu.Unlock()
				writeJSON(w, http.StatusOK, map[string]string{"status": "already_applied"})
				return
			}
			if tx.IdempotencyKey == event.Idempotency {
				s.mu.Unlock()
				writeJSON(w, http.StatusConflict, map[string]string{"error": "idempotency_already_applied"})
				return
			}
		}
		pending, exists := wallet.PendingTopUps[event.Idempotency]
		if !exists || pending.AmountCents != event.AmountCents {
			s.mu.Unlock()
			writeJSON(w, http.StatusConflict, map[string]string{"error": "topup_not_reserved"})
			return
		}
		otherPendingCents := pendingTopUpTotal(wallet) - pending.AmountCents
		if !canCreditBalance(wallet.BalanceCents+otherPendingCents, event.AmountCents, limits.MaxBalanceCents) {
			s.mu.Unlock()
			writeJSON(w, http.StatusConflict, map[string]string{"error": "wallet_balance_limit_50000_rub"})
			return
		}
		delete(wallet.PendingTopUps, event.Idempotency)
		wallet.BalanceCents += event.AmountCents
		wallet.Transactions = append([]transaction{{
			ID:             event.PaymentID,
			IdempotencyKey: event.Idempotency,
			Type:           "topup",
			Amount:         event.AmountCents,
			PaymentURL:     pending.PaymentURL,
			Status:         "paid",
			CreatedAt:      time.Now().UTC().Format(time.RFC3339),
		}}, wallet.Transactions...)
		err = s.saveLocked()
		if err != nil {
			wallet.BalanceCents -= event.AmountCents
			wallet.Transactions = wallet.Transactions[1:]
			wallet.PendingTopUps[event.Idempotency] = pending
		}
		s.mu.Unlock()
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "storage"})
			return
		}
		writeJSON(w, http.StatusOK, map[string]string{"status": "applied"})
	})

	mux.HandleFunc("/api/v1/bot/payout", func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost || !authBot(r) {
			writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "unauthorized"})
			return
		}
		var req payoutRequest
		if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid_json"})
			return
		}
		if req.AmountCents <= 0 || req.AmountCents > limits.MaxTopUpCents ||
			req.UserID == "" || req.Destination == "" {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid_payout"})
			return
		}
		if req.Idempotency == "" {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "idempotency_required"})
			return
		}
		s.mu.Lock()
		wallet := s.Wallets[req.UserID]
		if wallet == nil {
			s.mu.Unlock()
			writeJSON(w, http.StatusNotFound, map[string]string{"error": "wallet_not_found"})
			return
		}
		for _, tx := range wallet.Transactions {
			if tx.ID == req.Idempotency {
				s.mu.Unlock()
				writeJSON(w, http.StatusOK, map[string]string{"status": "already_applied"})
				return
			}
		}
		if !canCreditBalance(
			wallet.BalanceCents+pendingTopUpTotal(wallet),
			req.AmountCents,
			limits.MaxBalanceCents,
		) {
			s.mu.Unlock()
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "wallet_balance_limit_50000_rub"})
			return
		}
		wallet.BalanceCents += req.AmountCents
		wallet.Transactions = append([]transaction{{
			ID: req.Idempotency, Type: "bot_topup", Amount: req.AmountCents,
			Status: "paid", Recipient: req.Destination,
			CreatedAt: time.Now().UTC().Format(time.RFC3339),
		}}, wallet.Transactions...)
		err := s.saveLocked()
		s.mu.Unlock()
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "storage"})
			return
		}
		writeJSON(w, http.StatusOK, map[string]string{"status": "applied"})
	})

	addr := os.Getenv("AGYSHA_WALLET_ADDR")
	if addr == "" {
		addr = ":8080"
	}
	log.Printf("Agysha wallet server listening on %s", addr)
	log.Fatal(http.ListenAndServe(addr, cors(mux)))
}
