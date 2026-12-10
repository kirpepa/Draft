package httpapi

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"courseproject/backend/internal/accounts"
)

var testProfile = accounts.Profile{FirstName: "Анна", LastName: "Иванова", Contact: "Anna@mail.ru"}

type stubService struct {
	t   *testing.T
	err error
}

func (s stubService) CheckContact(_ context.Context, p accounts.Profile) (accounts.Contact, error) {
	s.t.Helper()
	if p != testProfile {
		s.t.Fatalf("profile = %+v", p)
	}
	return accounts.Contact{Type: "email", Value: "anna@mail.ru"}, s.err
}

func (s stubService) Register(ctx context.Context, p accounts.Profile, password string) (accounts.AuthResult, error) {
	s.t.Helper()
	if p != testProfile {
		s.t.Fatalf("profile = %+v", p)
	}
	return s.Login(ctx, p.Contact, password)
}

func (s stubService) Login(_ context.Context, contact, password string) (accounts.AuthResult, error) {
	s.t.Helper()
	if contact != testProfile.Contact || password != "Example123" {
		s.t.Fatal("incorrect credentials passed to service")
	}
	return accounts.AuthResult{Token: "example-token", ExpiresAt: time.Unix(100, 0).UTC()}, s.err
}

func (s stubService) Authenticate(_ context.Context, token string) (accounts.User, error) {
	s.t.Helper()
	if token != "example-token" {
		s.t.Fatalf("unexpected token %q", token)
	}
	return accounts.User{ID: "123"}, s.err
}

func (s stubService) Logout(ctx context.Context, token string) error {
	_, err := s.Authenticate(ctx, token)
	return err
}

func TestAuthEndpoints(t *testing.T) {
	profile := `{"first_name":"Анна","last_name":"Иванова","contact":"Anna@mail.ru"}`
	registration := strings.TrimSuffix(profile, "}") + `,"password":"Example123"}`
	login := `{"contact":"Anna@mail.ru","password":"Example123"}`
	for _, tc := range []struct {
		method, operation, body string
		serviceError            error
		status                  int
		contains                string
	}{
		{"POST", "check-contact", profile, nil, 200, `"available":true`},
		{"POST", "check-contact", profile, accounts.ErrContactTaken, 409, "Аккаунт с этой почтой уже существует"},
		{"POST", "check-contact", profile, &accounts.ValidationError{Fields: map[string]string{"first_name": "Введите корректное имя"}}, 422, `"first_name":"Введите корректное имя"`},
		{"POST", "check-contact", profile, errors.New("db"), 500, `"code":"internal_error"`},
		{"POST", "register", registration, nil, 201, `"token":"example-token"`},
		{"POST", "register", registration, accounts.ErrContactTaken, 409, `"code":"contact_taken"`},
		{"POST", "login", login, nil, 200, `"expires_at":"1970-01-01T00:01:40Z"`},
		{"POST", "login", login, accounts.ErrUnauthorized, 401, `"code":"invalid_credentials"`},
		{"POST", "logout", "", nil, 204, ""},
		{"POST", "logout", "", accounts.ErrUnauthorized, 401, `"code":"unauthorized"`},
		{"GET", "me", "", nil, 200, `"id":"123"`},
		{"GET", "me", "", accounts.ErrUnauthorized, 401, `"code":"unauthorized"`},
	} {
		t.Run(tc.operation, func(t *testing.T) {
			handler := New(stubService{t, tc.serviceError})
			r := httptest.NewRequest(tc.method, "/api/v1/auth/"+tc.operation, strings.NewReader(tc.body))
			r.Header.Set("Content-Type", "application/json; charset=utf-8")
			r.Header.Set("Authorization", "Bearer example-token")
			w := httptest.NewRecorder()
			handler.ServeHTTP(w, r)
			if tc.status == 204 && w.Body.Len() != 0 {
				t.Fatal("logout returned a body")
			}
			if w.Code != tc.status || (tc.status != 204 && !json.Valid(w.Body.Bytes())) || !strings.Contains(w.Body.String(), tc.contains) {
				t.Fatalf("got %d %s", w.Code, w.Body)
			}
			if w.Header().Get("Cache-Control") != "no-store" {
				t.Fatal("response may be cached")
			}
		})
	}
}

func TestInvalidRequestsStopBeforeService(t *testing.T) {
	for _, tc := range []struct {
		body, mediaType string
		status          int
	}{
		{`{}`, "text/plain", 415},
		{`{"contact":8}`, "application/json", 400},
		{`{"unknown":true}`, "application/json", 400},
		{`{} {}`, "application/json", 400},
		{`null`, "application/json", 400},
		{`[]`, "application/json", 400},
		{`{"contact":"` + strings.Repeat("a", 16<<10) + `"}`, "application/json", 413},
	} {
		r := httptest.NewRequest(http.MethodPost, "/api/v1/auth/check-contact", strings.NewReader(tc.body))
		r.Header.Set("Content-Type", tc.mediaType)
		w := httptest.NewRecorder()
		New(nil).ServeHTTP(w, r)
		if w.Code != tc.status {
			t.Fatalf("status = %d, want %d", w.Code, tc.status)
		}
	}
	for _, auth := range []string{"", "Bearer ", "Basic example-token", "Bearer first second", "Bearer first,second"} {
		r := httptest.NewRequest(http.MethodGet, "/api/v1/auth/me", nil)
		r.Header.Set("Authorization", auth)
		w := httptest.NewRecorder()
		New(nil).ServeHTTP(w, r)
		if w.Code != 401 || w.Header().Get("WWW-Authenticate") != "Bearer" {
			t.Fatalf("bad token returned %d %s", w.Code, w.Body)
		}
	}
}
