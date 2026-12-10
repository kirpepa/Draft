package accounts

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"errors"
	"time"
)

var (
	ErrContactTaken = errors.New("contact already registered")
	ErrUnauthorized = errors.New("invalid credentials or session")
)

type Contact struct {
	Type  string `json:"type"`
	Value string `json:"value"`
}

type Profile struct {
	FirstName string `json:"first_name"`
	LastName  string `json:"last_name"`
	Contact   string `json:"contact"`
}

type User struct {
	ID        string  `json:"id"`
	FirstName string  `json:"first_name"`
	LastName  string  `json:"last_name"`
	Contact   Contact `json:"contact"`
}

type AuthResult struct {
	User      User      `json:"user"`
	Token     string    `json:"token"`
	ExpiresAt time.Time `json:"expires_at"`
}

type Session struct {
	TokenHash []byte
	ExpiresAt time.Time
}

type Repository interface {
	ContactExists(context.Context, Contact) (bool, error)
	CreateAccount(context.Context, User, string, Session) (User, error)
	FindCredentials(context.Context, Contact) (User, string, error)
	CreateSession(context.Context, string, Session) error
	UserBySession(context.Context, []byte) (User, error)
	DeleteSession(context.Context, []byte) error
}

type Service struct {
	repo Repository
}

func NewService(repo Repository) *Service {
	return &Service{repo: repo}
}

func (s *Service) CheckContact(ctx context.Context, p Profile) (Contact, error) {
	user, fields := validateProfile(p)
	if len(fields) != 0 {
		return Contact{}, &ValidationError{Fields: fields}
	}
	exists, err := s.repo.ContactExists(ctx, user.Contact)
	if err != nil {
		return Contact{}, err
	}
	if exists {
		return Contact{}, ErrContactTaken
	}
	return user.Contact, nil
}

func (s *Service) Register(ctx context.Context, p Profile, password string) (AuthResult, error) {
	user, fields := validateProfile(p)
	if !validPassword(password) {
		fields["password"] = "Пароль должен содержать от 8 до 128 символов, хотя бы одну букву и одну цифру"
	}
	if len(fields) != 0 {
		return AuthResult{}, &ValidationError{Fields: fields}
	}
	hash, err := hashPassword(password)
	if err != nil {
		return AuthResult{}, err
	}
	token, session, err := newSession()
	if err != nil {
		return AuthResult{}, err
	}
	user, err = s.repo.CreateAccount(ctx, user, hash, session)
	if err != nil {
		return AuthResult{}, err
	}
	return AuthResult{User: user, Token: token, ExpiresAt: session.ExpiresAt}, nil
}

func (s *Service) Login(ctx context.Context, value, password string) (AuthResult, error) {
	contact, problem := parseContact(value)
	if problem != "" || !validPassword(password) {
		return AuthResult{}, ErrUnauthorized
	}
	user, hash, err := s.repo.FindCredentials(ctx, contact)
	if err != nil {
		return AuthResult{}, err
	}
	match, err := verifyPassword(hash, password)
	if err != nil {
		return AuthResult{}, err
	}
	if !match {
		return AuthResult{}, ErrUnauthorized
	}
	token, session, err := newSession()
	if err != nil {
		return AuthResult{}, err
	}
	if err := s.repo.CreateSession(ctx, user.ID, session); err != nil {
		return AuthResult{}, err
	}
	return AuthResult{User: user, Token: token, ExpiresAt: session.ExpiresAt}, nil
}

func newSession() (string, Session, error) {
	var secret [32]byte
	if _, err := rand.Read(secret[:]); err != nil {
		return "", Session{}, err
	}
	token := base64.RawURLEncoding.EncodeToString(secret[:])
	sum := sha256.Sum256(secret[:])
	return token, Session{TokenHash: sum[:], ExpiresAt: time.Now().UTC().Add(30 * 24 * time.Hour)}, nil
}

func sessionHash(token string) ([]byte, error) {
	if len(token) != base64.RawURLEncoding.EncodedLen(32) {
		return nil, ErrUnauthorized
	}
	raw, err := base64.RawURLEncoding.Strict().DecodeString(token)
	if err != nil || len(raw) != 32 {
		return nil, ErrUnauthorized
	}
	sum := sha256.Sum256(raw)
	return sum[:], nil
}

func (s *Service) Authenticate(ctx context.Context, token string) (User, error) {
	sum, err := sessionHash(token)
	if err != nil {
		return User{}, err
	}
	return s.repo.UserBySession(ctx, sum)
}

func (s *Service) Logout(ctx context.Context, token string) error {
	sum, err := sessionHash(token)
	if err != nil {
		return err
	}
	return s.repo.DeleteSession(ctx, sum)
}
