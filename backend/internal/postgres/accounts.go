package postgres

import (
	"context"
	"encoding/hex"
	"errors"

	"courseproject/backend/internal/accounts"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"
)

type Store struct {
	pool *pgxpool.Pool
}

func New(pool *pgxpool.Pool) *Store {
	return &Store{pool: pool}
}

func (s *Store) ContactExists(ctx context.Context, c accounts.Contact) (bool, error) {
	var exists bool
	err := s.pool.QueryRow(ctx, `
		SELECT EXISTS (
			SELECT FROM users WHERE contact_type = $1 AND contact_value = $2
		)`, c.Type, c.Value).Scan(&exists)
	return exists, err
}

func (s *Store) CreateAccount(ctx context.Context, u accounts.User, passwordHash string, session accounts.Session) (accounts.User, error) {
	err := pgx.BeginFunc(ctx, s.pool, func(tx pgx.Tx) error {
		err := tx.QueryRow(ctx, `
			INSERT INTO users (first_name, last_name, contact_type, contact_value, password_hash)
			VALUES ($1, $2, $3, $4, $5) RETURNING id`,
			u.FirstName, u.LastName, u.Contact.Type, u.Contact.Value, passwordHash,
		).Scan(&u.ID)
		if err != nil {
			var pgErr *pgconn.PgError
			if errors.As(err, &pgErr) && pgErr.Code == "23505" && pgErr.ConstraintName == "users_contact_unique" {
				return accounts.ErrContactTaken
			}
			return err
		}
		return insertSession(ctx, tx, u.ID, session)
	})
	if err != nil {
		return accounts.User{}, err
	}
	return u, nil
}

func (s *Store) FindCredentials(ctx context.Context, c accounts.Contact) (accounts.User, string, error) {
	u := accounts.User{Contact: c}
	var passwordHash string
	err := s.pool.QueryRow(ctx, `
		SELECT id, first_name, last_name, password_hash
		FROM users WHERE contact_type = $1 AND contact_value = $2`,
		c.Type, c.Value,
	).Scan(&u.ID, &u.FirstName, &u.LastName, &passwordHash)
	if errors.Is(err, pgx.ErrNoRows) {
		return accounts.User{}, "", accounts.ErrUnauthorized
	}
	return u, passwordHash, err
}

type executor interface {
	Exec(context.Context, string, ...any) (pgconn.CommandTag, error)
}

func insertSession(ctx context.Context, db executor, userID string, session accounts.Session) error {
	_, err := db.Exec(ctx, `
		INSERT INTO sessions (user_id, token_hash, expires_at) VALUES ($1, $2, $3)`,
		userID, hex.EncodeToString(session.TokenHash), session.ExpiresAt)
	return err
}

func (s *Store) CreateSession(ctx context.Context, userID string, session accounts.Session) error {
	return insertSession(ctx, s.pool, userID, session)
}

func (s *Store) UserBySession(ctx context.Context, tokenHash []byte) (accounts.User, error) {
	var u accounts.User
	err := s.pool.QueryRow(ctx, `
		SELECT u.id, u.first_name, u.last_name, u.contact_type, u.contact_value
		FROM users u JOIN sessions s ON s.user_id = u.id
		WHERE s.token_hash = $1 AND s.expires_at > now()`,
		hex.EncodeToString(tokenHash),
	).Scan(&u.ID, &u.FirstName, &u.LastName, &u.Contact.Type, &u.Contact.Value)
	if errors.Is(err, pgx.ErrNoRows) {
		return accounts.User{}, accounts.ErrUnauthorized
	}
	return u, err
}

func (s *Store) DeleteSession(ctx context.Context, tokenHash []byte) error {
	result, err := s.pool.Exec(ctx, "DELETE FROM sessions WHERE token_hash = $1 AND expires_at > now()", hex.EncodeToString(tokenHash))
	if err != nil {
		return err
	}
	if result.RowsAffected() == 0 {
		return accounts.ErrUnauthorized
	}
	return nil
}
