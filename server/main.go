package main

import (
	"context"
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"io"
	"log"
	"net/http"
	"os"
	"strings"
	"sync"
	"time"
)

const maxPayoutCents int64 = 50_000_00

type transaction struct {
	ID        string `json:"id"`
	Type      string `json:"type"`
	Amount    int64  `json:"amountCents"`
	Recipient string `json:"recipient,omitempty"`
	Status    string `json:"status"`
	CreatedAt string `json:"createdAt"`
}

type wallet struct {
	ID           string        `json:"id"`
	Token        string        `json:"-"`
	BalanceCents int64         `json:"balanceCents"`
	Transactions []transaction `json:"transactions"`
	PayoutToday  int64         `json:"payoutTodayCents"`
	PayoutDay    string        `json:"-"`
}

type store struct {
	mu      sync.Mutex
	path    string
	Wallets map[string]*wallet `json:"wallets"`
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
	Status      string `json:"status"`
}

func randomHex(n int) (string, error) {
	b := make([]byte, n)
	if _, err := rand.Read(b); err != nil {
		return "", err
	}
	return hex.EncodeToString(b), nil
}

func loadStore(path string) (*store, error) {
	s := &store{path: path, Wallets: make(map[string]*wallet)}
	raw, err := os.ReadFile(path)
	if errors.Is(err, os.ErrNotExist) {
		return s, nil
	}
	if err != nil {
		return nil, err
	}
	if err := json.Unmarshal(raw, s); err != nil {
		return nil, err
	}
	if s.Wallets == nil {
		s.Wallets = make(map[string]*wallet)
	}
	return s, nil
}

func (s *store) saveLocked() error {
	raw, err := json.MarshalIndent(s, "", "  ")
	if err != nil {
		return err
	}
	tmp := s.path + ".tmp"
	if err := os.WriteFile(tmp, raw, 0600); err != nil {
		return err
	}
	return os.Rename(tmp, s.path)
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
	if w == nil || w.Token != token {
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
	storePath := os.Getenv("AGYSHA_WALLET_DB")
	if storePath == "" {
		storePath = "./agysha-wallet.json"
	}
	s, err := loadStore(storePath)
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
		s.Wallets[id] = &wallet{ID: id, Token: token, Transactions: []transaction{}}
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
		writeJSON(w, http.StatusOK, wallet)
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
		if req.AmountCents <= 0 || req.AmountCents > maxPayoutCents {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "limit_50000_rub"})
			return
		}
		if strings.TrimSpace(req.Destination) == "" {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "destination_required"})
			return
		}
		if req.Idempotency == "" {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "idempotency_required"})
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
		if wallet.PayoutToday+req.AmountCents > maxPayoutCents {
			s.mu.Unlock()
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "daily_limit_50000_rub"})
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
		providerURL := os.Getenv("AGYSHA_PAYOUT_API_URL")
		providerToken := os.Getenv("AGYSHA_PAYOUT_API_TOKEN")
		if providerURL == "" || providerToken == "" {
			writeJSON(w, http.StatusServiceUnavailable, map[string]string{
				"error": "provider_not_configured",
			})
			return
		}
		payload, _ := json.Marshal(map[string]any{
			"userId": wallet.ID, "amountCents": req.AmountCents,
			"destination": req.Destination, "idempotencyKey": req.Idempotency,
		})
		httpReq, _ := http.NewRequestWithContext(ctx, http.MethodPost, providerURL, strings.NewReader(string(payload)))
		httpReq.Header.Set("Authorization", "Bearer "+providerToken)
		httpReq.Header.Set("Content-Type", "application/json")
		resp, err := http.DefaultClient.Do(httpReq)
		if err != nil {
			s.mu.Lock()
			wallet.BalanceCents += req.AmountCents
			wallet.PayoutToday -= req.AmountCents
			for i := range wallet.Transactions {
				if wallet.Transactions[i].ID == req.Idempotency {
					wallet.Transactions[i].Status = "provider_unavailable"
				}
			}
			_ = s.saveLocked()
			s.mu.Unlock()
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
			_ = s.saveLocked()
			s.mu.Unlock()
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
		if req.AmountCents <= 0 || req.AmountCents > maxPayoutCents {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "limit_50000_rub"})
			return
		}
		if req.Idempotency == "" {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "idempotency_required"})
			return
		}

		providerURL := os.Getenv("AGYSHA_SBP_API_URL")
		providerToken := os.Getenv("AGYSHA_SBP_API_TOKEN")
		if providerURL == "" || providerToken == "" {
			writeJSON(w, http.StatusServiceUnavailable, map[string]string{
				"error": "sbp_not_configured",
			})
			return
		}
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
		resp, err := http.DefaultClient.Do(httpReq)
		if err != nil {
			writeJSON(w, http.StatusBadGateway, map[string]string{"error": "provider_unavailable"})
			return
		}
		defer resp.Body.Close()
		body, _ := io.ReadAll(io.LimitReader(resp.Body, 1<<20))
		if resp.StatusCode < 200 || resp.StatusCode >= 300 {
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
		}
		wallet.BalanceCents += event.AmountCents
		wallet.Transactions = append([]transaction{{
			ID: event.PaymentID, Type: "topup", Amount: event.AmountCents,
			Status: "paid", CreatedAt: time.Now().UTC().Format(time.RFC3339),
		}}, wallet.Transactions...)
		err = s.saveLocked()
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
		if req.AmountCents <= 0 || req.AmountCents > maxPayoutCents ||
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
