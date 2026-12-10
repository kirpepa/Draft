package accounts

import (
	"bytes"
	"context"
	"errors"
	"strings"
	"testing"
	"time"
)

type memoryRepository struct {
	user     User
	hash     string
	sessions map[string]Session
}

func (r *memoryRepository) ContactExists(_ context.Context, c Contact) (bool, error) {
	return r.user.Contact == c, nil
}

func (r *memoryRepository) CreateAccount(_ context.Context, u User, h string, s Session) (User, error) {
	if u.Contact == r.user.Contact {
		return User{}, ErrContactTaken
	}
	u.ID = "1"
	r.user, r.hash = u, h
	r.sessions[string(s.TokenHash)] = s
	return u, nil
}

func (r *memoryRepository) FindCredentials(_ context.Context, c Contact) (User, string, error) {
	if c != r.user.Contact {
		return User{}, "", ErrUnauthorized
	}
	return r.user, r.hash, nil
}

func (r *memoryRepository) CreateSession(_ context.Context, id string, s Session) error {
	if id != r.user.ID {
		return ErrUnauthorized
	}
	r.sessions[string(s.TokenHash)] = s
	return nil
}

func (r *memoryRepository) UserBySession(_ context.Context, key []byte) (User, error) {
	s, ok := r.sessions[string(key)]
	if !ok || !time.Now().Before(s.ExpiresAt) {
		return User{}, ErrUnauthorized
	}
	return r.user, nil
}

func (r *memoryRepository) DeleteSession(_ context.Context, key []byte) error {
	delete(r.sessions, string(key))
	return nil
}

func TestAccountLifecycle(t *testing.T) {
	ctx := context.Background()
	repo := &memoryRepository{sessions: make(map[string]Session)}
	s := NewService(repo)
	profile := Profile{" Анна ", "Смирнова", "89991234567"}
	const password = "правильный1"

	if _, err := s.CheckContact(ctx, profile); err != nil || repo.user.ID != "" {
		t.Fatalf("preflight changed state or failed: %v", err)
	}
	reg, err := s.Register(ctx, profile, password)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.HasPrefix(repo.hash, "$argon2id$") || strings.Contains(repo.hash, password) {
		t.Fatal("password storage does not use encoded Argon2id")
	}
	sum, err := sessionHash(reg.Token)
	if err != nil || bytes.Equal(sum, []byte(reg.Token)) || !repo.sessions[string(sum)].ExpiresAt.Equal(reg.ExpiresAt) {
		t.Fatalf("session token or expiry does not match stored session: %v", err)
	}
	if reg.User.Contact.Value != "+79991234567" || reg.User.FirstName != "Анна" {
		t.Fatalf("unexpected user: %+v", reg.User)
	}
	profile.Contact = "79991234567"
	if _, err := s.CheckContact(ctx, profile); !errors.Is(err, ErrContactTaken) {
		t.Fatalf("duplicate check err: %v", err)
	}
	if _, err := s.Register(ctx, profile, password); !errors.Is(err, ErrContactTaken) {
		t.Fatalf("duplicate registration err: %v", err)
	}
	if _, err := s.Login(ctx, profile.Contact, "wrongPass1"); !errors.Is(err, ErrUnauthorized) {
		t.Fatalf("bad password err: %v", err)
	}
	login, err := s.Login(ctx, profile.Contact, password)
	if err != nil || login.Token == reg.Token {
		t.Fatalf("login did not issue a fresh token: %v", err)
	}
	if err := s.Logout(ctx, reg.Token); err != nil {
		t.Fatal(err)
	}
	for _, token := range []string{reg.Token, "", "wrong"} {
		if _, err := s.Authenticate(ctx, token); !errors.Is(err, ErrUnauthorized) {
			t.Fatalf("invalid session err: %v", err)
		}
	}
	if u, err := s.Authenticate(ctx, login.Token); err != nil || u != reg.User {
		t.Fatalf("second session returned %v, %v", u, err)
	}
}
