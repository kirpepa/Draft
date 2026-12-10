package accounts

import (
	"regexp"
	"strings"
	"unicode"
	"unicode/utf8"
)

var (
	emailPattern = regexp.MustCompile(`^[A-Za-z0-9_-]+(\.[A-Za-z0-9_-]+)*@([A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?\.)+[A-Za-z]{2,}$`)
	phonePattern = regexp.MustCompile(`^(\+7|7|8)9[0-9]{9}$`)
)

type ValidationError struct {
	Fields map[string]string
}

func (e *ValidationError) Error() string {
	return "invalid registration fields"
}

func validateProfile(p Profile) (User, map[string]string) {
	first := strings.Trim(p.FirstName, " ")
	last := strings.Trim(p.LastName, " ")
	fields := make(map[string]string)
	if !validName(first) {
		fields["first_name"] = "Введите корректное имя"
	}
	if !validName(last) {
		fields["last_name"] = "Введите корректную фамилию"
	}
	contact, problem := parseContact(p.Contact)
	if problem != "" {
		fields["contact"] = problem
	}
	return User{FirstName: first, LastName: last, Contact: contact}, fields
}

func validName(name string) bool {
	if utf8.RuneCountInString(name) > 100 {
		return false
	}
	afterLetter := false
	for _, r := range name {
		switch {
		case unicode.IsLetter(r) && unicode.In(r, unicode.Latin, unicode.Cyrillic):
			afterLetter = true
		case afterLetter && (r == ' ' || r == '-'):
			afterLetter = false
		default:
			return false
		}
	}
	return afterLetter
}

func parseContact(value string) (Contact, string) {
	switch {
	case strings.Contains(value, "@"):
		if len(value) > 255 || !emailPattern.MatchString(value) {
			return Contact{}, "Введите корректную почту"
		}
		return Contact{Type: "email", Value: strings.ToLower(value)}, ""
	case strings.HasPrefix(value, "+7"), strings.HasPrefix(value, "7"), strings.HasPrefix(value, "8"):
		if !phonePattern.MatchString(value) {
			return Contact{}, "Введите корректный номер телефона"
		}
		return Contact{Type: "phone", Value: "+7" + value[len(value)-10:]}, ""
	default:
		return Contact{}, "Введите корректную почту или телефон"
	}
}

func validPassword(value string) bool {
	n := utf8.RuneCountInString(value)
	return n >= 8 && n <= 128 &&
		strings.IndexFunc(value, unicode.IsLetter) >= 0 &&
		strings.IndexFunc(value, unicode.IsDigit) >= 0
}
