package main

import (
	"net/http"
	"net/http/httptest"
	"regexp"
	"strings"
	"testing"
)

// Testes minimos do auth-service. Nenhum deles acessa o banco:
// os casos escolhidos retornam antes de qualquer consulta.

func TestGenerateAPIKeyNaoVazioEUnico(t *testing.T) {
	k1, err := generateAPIKey()
	if err != nil {
		t.Fatalf("erro inesperado: %v", err)
	}
	k2, err := generateAPIKey()
	if err != nil {
		t.Fatalf("erro inesperado: %v", err)
	}

	if k1 == "" || k2 == "" {
		t.Fatal("a chave gerada nao pode ser vazia")
	}
	if !strings.HasPrefix(k1, "tm_key_") {
		t.Errorf("prefixo esperado tm_key_, obtido %q", k1)
	}
	if k1 == k2 {
		t.Error("duas chaves geradas em sequencia nao podem ser iguais")
	}
}

func TestHashAPIKeyDeterministico(t *testing.T) {
	h1 := hashAPIKey("chave-de-teste")
	h2 := hashAPIKey("chave-de-teste")

	if h1 != h2 {
		t.Error("o hash da mesma chave deve ser sempre igual")
	}
	if !regexp.MustCompile(`^[0-9a-f]{64}$`).MatchString(h1) {
		t.Errorf("hash deve ter 64 caracteres hexadecimais, obtido %q", h1)
	}
	if hashAPIKey("outra-chave") == h1 {
		t.Error("chaves diferentes devem gerar hashes diferentes")
	}
}

func TestBearerKey(t *testing.T) {
	casos := []struct {
		header string
		espera string
	}{
		{"Bearer abc123", "abc123"},
		{"bearer abc123", "abc123"},
		{"", ""},
		{"Basic abc123", ""},
		{"Bearer", ""},
		{"Bearer a b", ""},
	}

	for _, c := range casos {
		r := httptest.NewRequest(http.MethodGet, "/validate", nil)
		if c.header != "" {
			r.Header.Set("Authorization", c.header)
		}
		if got := bearerKey(r); got != c.espera {
			t.Errorf("header %q: esperado %q, obtido %q", c.header, c.espera, got)
		}
	}
}

func TestHealthHandler(t *testing.T) {
	app := &App{}

	rec := httptest.NewRecorder()
	app.healthHandler(rec, httptest.NewRequest(http.MethodGet, "/health", nil))
	if rec.Code != http.StatusOK {
		t.Errorf("GET /health: esperado 200, obtido %d", rec.Code)
	}

	rec = httptest.NewRecorder()
	app.healthHandler(rec, httptest.NewRequest(http.MethodPost, "/health", nil))
	if rec.Code != http.StatusMethodNotAllowed {
		t.Errorf("POST /health: esperado 405, obtido %d", rec.Code)
	}
}

func TestValidateKeyHandlerSemBearer(t *testing.T) {
	// DB nil: o handler deve responder 401 antes de consultar o banco.
	app := &App{}

	rec := httptest.NewRecorder()
	app.validateKeyHandler(rec, httptest.NewRequest(http.MethodGet, "/validate", nil))

	if rec.Code != http.StatusUnauthorized {
		t.Errorf("esperado 401, obtido %d", rec.Code)
	}
}

func TestMasterKeyAuthMiddleware(t *testing.T) {
	app := &App{MasterKey: "chave-mestra-de-teste"}
	chamou := false
	next := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		chamou = true
		w.WriteHeader(http.StatusNoContent)
	})
	handler := app.masterKeyAuthMiddleware(next)

	for _, header := range []string{"", "Bearer chave-errada"} {
		chamou = false
		r := httptest.NewRequest(http.MethodPost, "/admin/keys", nil)
		if header != "" {
			r.Header.Set("Authorization", header)
		}
		rec := httptest.NewRecorder()
		handler.ServeHTTP(rec, r)

		if rec.Code != http.StatusForbidden {
			t.Errorf("header %q: esperado 403, obtido %d", header, rec.Code)
		}
		if chamou {
			t.Errorf("header %q: o proximo handler nao deveria ser chamado", header)
		}
	}

	chamou = false
	r := httptest.NewRequest(http.MethodPost, "/admin/keys", nil)
	r.Header.Set("Authorization", "Bearer chave-mestra-de-teste")
	rec := httptest.NewRecorder()
	handler.ServeHTTP(rec, r)
	if !chamou || rec.Code != http.StatusNoContent {
		t.Errorf("chave correta: esperado repassar ao handler, obtido %d", rec.Code)
	}
}
