package postgres

import (
	"context"
	"fmt"
	"io/fs"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

func Migrate(ctx context.Context, pool *pgxpool.Pool, files fs.FS) error {
	paths, err := fs.Glob(files, "*.sql")
	if err != nil {
		return err
	}
	if len(paths) == 0 {
		return fmt.Errorf("no SQL migrations found")
	}

	return pgx.BeginFunc(ctx, pool, func(tx pgx.Tx) error {
		if _, err := tx.Exec(ctx, "SELECT pg_advisory_xact_lock(716246058297)"); err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, "CREATE TABLE IF NOT EXISTS schema_migrations (filename text PRIMARY KEY)"); err != nil {
			return err
		}
		for _, path := range paths {
			if err := applyMigration(ctx, tx, files, path); err != nil {
				return fmt.Errorf("migration %s: %w", path, err)
			}
		}
		return nil
	})
}

func applyMigration(ctx context.Context, tx pgx.Tx, files fs.FS, path string) error {
	var applied bool
	if err := tx.QueryRow(ctx, "SELECT EXISTS (SELECT FROM schema_migrations WHERE filename = $1)", path).Scan(&applied); err != nil {
		return err
	}
	if applied {
		return nil
	}
	script, err := fs.ReadFile(files, path)
	if err != nil {
		return err
	}
	if _, err := tx.Exec(ctx, string(script)); err != nil {
		return err
	}
	_, err = tx.Exec(ctx, "INSERT INTO schema_migrations (filename) VALUES ($1)", path)
	return err
}
