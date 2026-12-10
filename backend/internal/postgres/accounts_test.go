package postgres_test

import (
	"context"
	"errors"
	"fmt"
	"os"
	"testing"
	"time"

	"courseproject/backend/internal/accounts"
	"courseproject/backend/internal/postgres"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

func testDatabase(t *testing.T) *pgxpool.Pool {
	t.Helper()
	url := os.Getenv("TEST_DATABASE_URL")
	if url == "" {
		t.Skip("set TEST_DATABASE_URL to run PostgreSQL integration tests")
	}
	ctx := t.Context()
	cfg, err := pgxpool.ParseConfig(url)
	if err != nil {
		t.Fatal(err)
	}
	admin, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(admin.Close)
	schema := pgx.Identifier{fmt.Sprintf("test_accounts_%d", time.Now().UnixNano())}.Sanitize()
	if _, err := admin.Exec(ctx, "CREATE SCHEMA "+schema); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() {
		cleanupCtx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
		defer cancel()
		if _, err := admin.Exec(cleanupCtx, "DROP SCHEMA "+schema+" CASCADE"); err != nil {
			t.Error(err)
		}
	})
	scopedCfg := cfg.Copy()
	scopedCfg.ConnConfig.RuntimeParams["search_path"] = schema
	pool, err := pgxpool.NewWithConfig(ctx, scopedCfg)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(pool.Close)
	return pool
}

func TestAccountAndSessionLifecycle(t *testing.T) {
	pool := testDatabase(t)
	ctx := t.Context()
	migrations := os.DirFS("../../migrations")
	migrated := make(chan error, 2)
	for range 2 {
		go func() { migrated <- postgres.Migrate(ctx, pool, migrations) }()
	}
	for range 2 {
		if err := <-migrated; err != nil {
			t.Fatal(err)
		}
	}

	store := postgres.New(pool)
	u := accounts.User{
		FirstName: "Анна",
		LastName:  "Иванова",
		Contact:   accounts.Contact{Type: "email", Value: "anna@example.org"},
	}
	first := accounts.Session{TokenHash: []byte("first hash"), ExpiresAt: time.Now().Add(time.Hour)}
	registered, err := store.CreateAccount(ctx, u, "encoded password", first)
	if err != nil || registered.ID == "" {
		t.Fatalf("register: %+v, %v", registered, err)
	}
	if _, err := store.CreateAccount(ctx, u, "other hash", first); !errors.Is(err, accounts.ErrContactTaken) {
		t.Fatalf("duplicate contact: %v", err)
	}
	found, hash, err := store.FindCredentials(ctx, u.Contact)
	if err != nil || hash != "encoded password" || found != registered {
		t.Fatalf("credentials: %+v, %q, %v", found, hash, err)
	}
	active, err := store.UserBySession(ctx, first.TokenHash)
	if err != nil || active != registered {
		t.Fatalf("active session: %+v, %v", active, err)
	}

	other := u
	other.Contact.Value = "another@example.org"
	if _, err := store.CreateAccount(ctx, other, "encoded password", first); err == nil || errors.Is(err, accounts.ErrContactTaken) {
		t.Fatalf("duplicate session hash: %v", err)
	}
	if exists, err := store.ContactExists(ctx, other.Contact); err != nil || exists {
		t.Fatalf("account leaked after failed session insert: exists=%t, err=%v", exists, err)
	}
	if _, _, err := store.FindCredentials(ctx, other.Contact); !errors.Is(err, accounts.ErrUnauthorized) {
		t.Fatalf("unknown contact: %v", err)
	}

	expired := accounts.Session{TokenHash: []byte("second hash"), ExpiresAt: time.Now().Add(-time.Hour)}
	if err := store.CreateSession(ctx, registered.ID, expired); err != nil {
		t.Fatal(err)
	}
	if _, err := store.UserBySession(ctx, expired.TokenHash); !errors.Is(err, accounts.ErrUnauthorized) {
		t.Fatalf("expired session: %v", err)
	}
	if err := store.DeleteSession(ctx, first.TokenHash); err != nil {
		t.Fatal(err)
	}
	if _, err := store.UserBySession(ctx, first.TokenHash); !errors.Is(err, accounts.ErrUnauthorized) {
		t.Fatalf("deleted session: %v", err)
	}
}
