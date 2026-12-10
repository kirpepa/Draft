package accounts

import (
	"crypto/rand"
	"crypto/subtle"
	"encoding/base64"
	"errors"
	"fmt"
	"strings"

	"golang.org/x/crypto/argon2"
)

const (
	hashMemory  = 19 * 1024
	hashTime    = 2
	hashThreads = 1
	hashLength  = 32
)

var hashPrefix = fmt.Sprintf("$argon2id$v=%d$m=%d,t=%d,p=%d$", argon2.Version, hashMemory, hashTime, hashThreads)

func hashPassword(password string) (string, error) {
	var salt [16]byte
	if _, err := rand.Read(salt[:]); err != nil {
		return "", err
	}
	key := argon2.IDKey([]byte(password), salt[:], hashTime, hashMemory, hashThreads, hashLength)
	return hashPrefix + base64.RawStdEncoding.EncodeToString(salt[:]) + "$" + base64.RawStdEncoding.EncodeToString(key), nil
}

func verifyPassword(hash, password string) (bool, error) {
	body, ok := strings.CutPrefix(hash, hashPrefix)
	saltText, keyText, found := strings.Cut(body, "$")
	salt, saltErr := base64.RawStdEncoding.Strict().DecodeString(saltText)
	key, keyErr := base64.RawStdEncoding.Strict().DecodeString(keyText)
	if !ok || !found || saltErr != nil || keyErr != nil || len(salt) != 16 || len(key) != hashLength {
		return false, errors.New("invalid stored password hash")
	}
	candidate := argon2.IDKey([]byte(password), salt, hashTime, hashMemory, hashThreads, hashLength)
	return subtle.ConstantTimeCompare(key, candidate) == 1, nil
}
