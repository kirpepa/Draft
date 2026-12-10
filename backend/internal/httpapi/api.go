package httpapi

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"mime"
	"net/http"
	"strings"

	"courseproject/backend/internal/accounts"
)

type accountService interface {
	CheckContact(context.Context, accounts.Profile) (accounts.Contact, error)
	Register(context.Context, accounts.Profile, string) (accounts.AuthResult, error)
	Login(context.Context, string, string) (accounts.AuthResult, error)
	Authenticate(context.Context, string) (accounts.User, error)
	Logout(context.Context, string) error
}

type api struct {
	accounts accountService
}

func New(service accountService) http.Handler {
	a := api{accounts: service}
	mux := http.NewServeMux()
	mux.HandleFunc("POST /api/v1/auth/check-contact", a.checkContact)
	mux.HandleFunc("POST /api/v1/auth/register", a.register)
	mux.HandleFunc("POST /api/v1/auth/login", a.login)
	mux.HandleFunc("GET /api/v1/auth/me", withBearer(a.me))
	mux.HandleFunc("POST /api/v1/auth/logout", withBearer(a.logout))
	return mux
}

func (a api) checkContact(w http.ResponseWriter, r *http.Request) {
	var profile accounts.Profile
	if !readJSON(w, r, &profile) {
		return
	}
	contact, err := a.accounts.CheckContact(r.Context(), profile)
	if err != nil {
		writeAccountError(w, err, profile.Contact)
		return
	}
	writeJSON(w, http.StatusOK, struct {
		Available bool             `json:"available"`
		Contact   accounts.Contact `json:"contact"`
	}{true, contact})
}

func (a api) register(w http.ResponseWriter, r *http.Request) {
	var request struct {
		accounts.Profile
		Password string `json:"password"`
	}
	if !readJSON(w, r, &request) {
		return
	}
	result, err := a.accounts.Register(r.Context(), request.Profile, request.Password)
	if err != nil {
		writeAccountError(w, err, request.Contact)
		return
	}
	writeJSON(w, http.StatusCreated, result)
}

func (a api) login(w http.ResponseWriter, r *http.Request) {
	var request struct {
		Contact  string `json:"contact"`
		Password string `json:"password"`
	}
	if !readJSON(w, r, &request) {
		return
	}
	result, err := a.accounts.Login(r.Context(), request.Contact, request.Password)
	if err != nil {
		writeAccountError(w, err, "")
		return
	}
	writeJSON(w, http.StatusOK, result)
}

func withBearer(next func(http.ResponseWriter, *http.Request, string)) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		headers := r.Header.Values("Authorization")
		if len(headers) != 1 {
			writeUnauthorized(w)
			return
		}
		scheme, token, ok := strings.Cut(headers[0], " ")
		if !ok || !strings.EqualFold(scheme, "Bearer") || token == "" || strings.ContainsAny(token, " \t,") {
			writeUnauthorized(w)
			return
		}
		next(w, r, token)
	}
}

func (a api) me(w http.ResponseWriter, r *http.Request, token string) {
	user, err := a.accounts.Authenticate(r.Context(), token)
	if err != nil {
		writeSessionError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, user)
}

func (a api) logout(w http.ResponseWriter, r *http.Request, token string) {
	if err := a.accounts.Logout(r.Context(), token); err != nil {
		writeSessionError(w, err)
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	w.WriteHeader(http.StatusNoContent)
}

func writeSessionError(w http.ResponseWriter, err error) {
	if errors.Is(err, accounts.ErrUnauthorized) {
		writeUnauthorized(w)
		return
	}
	writeAccountError(w, err, "")
}

func writeUnauthorized(w http.ResponseWriter) {
	w.Header().Set("WWW-Authenticate", "Bearer")
	writeJSON(w, http.StatusUnauthorized, apiError{Code: "unauthorized"})
}

type apiError struct {
	Code   string            `json:"code"`
	Fields map[string]string `json:"fields,omitempty"`
}

func writeAccountError(w http.ResponseWriter, err error, contact string) {
	var invalid *accounts.ValidationError
	switch {
	case errors.As(err, &invalid):
		writeJSON(w, http.StatusUnprocessableEntity, apiError{Code: "validation_error", Fields: invalid.Fields})
	case errors.Is(err, accounts.ErrContactTaken):
		message := "Аккаунт с этим номером уже существует"
		if strings.Contains(contact, "@") {
			message = "Аккаунт с этой почтой уже существует"
		}
		writeJSON(w, http.StatusConflict, apiError{Code: "contact_taken", Fields: map[string]string{"contact": message}})
	case errors.Is(err, accounts.ErrUnauthorized):
		writeJSON(w, http.StatusUnauthorized, apiError{Code: "invalid_credentials"})
	default:
		writeJSON(w, http.StatusInternalServerError, apiError{Code: "internal_error"})
	}
}

func readJSON[T any](w http.ResponseWriter, r *http.Request, dst *T) bool {
	mediaType, _, err := mime.ParseMediaType(r.Header.Get("Content-Type"))
	if err != nil || mediaType != "application/json" {
		writeJSON(w, http.StatusUnsupportedMediaType, apiError{Code: "unsupported_media_type"})
		return false
	}
	decoder := json.NewDecoder(http.MaxBytesReader(w, r.Body, 16<<10))
	decoder.DisallowUnknownFields()
	value := dst
	err = decoder.Decode(&value)
	if err == nil && value != nil {
		if err = decoder.Decode(new(json.RawMessage)); errors.Is(err, io.EOF) {
			return true
		}
	}
	var limit *http.MaxBytesError
	if errors.As(err, &limit) {
		writeJSON(w, http.StatusRequestEntityTooLarge, apiError{Code: "body_too_large"})
	} else {
		writeJSON(w, http.StatusBadRequest, apiError{Code: "invalid_json"})
	}
	return false
}

func writeJSON(w http.ResponseWriter, status int, value any) {
	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("Cache-Control", "no-store")
	w.WriteHeader(status)
	json.NewEncoder(w).Encode(value)
}
