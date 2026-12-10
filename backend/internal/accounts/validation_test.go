package accounts

import (
	"strings"
	"testing"
)

func TestContactNormalization(t *testing.T) {
	for input, expected := range map[string]Contact{
		"Ann.A_2@Ma-il.Ru": {"email", "ann.a_2@ma-il.ru"},
		"89991234567":      {"phone", "+79991234567"},
		"79991234567":      {"phone", "+79991234567"},
		"+79991234567":     {"phone", "+79991234567"},
	} {
		got, problem := parseContact(input)
		if got != expected || problem != "" {
			t.Errorf("%q: got %v, %q", input, got, problem)
		}
	}
	for _, input := range []string{
		"", ".a@mail.ru", "a..b@mail.ru", "a.@mail.ru", "a@-mail.ru", "a@mail-.ru", "a@mail.r",
		"a@mail..ru", "a@mail.r2", "а@mail.ru", "a+1@mail.ru", "a@ma_il.ru", "a@@mail.ru",
		"a@mail.ru ", "a@mail.ru\n", strings.Repeat("a", 250) + "@mail.ru",
		"7999123456", "+7(999)1234567", "899912345678", "+78121234567", "+19991234567",
	} {
		if _, problem := parseContact(input); problem == "" {
			t.Errorf("%q accepted", input)
		}
	}
}

func TestProfileValidation(t *testing.T) {
	got, fields := validateProfile(Profile{" Анна-Мария ", "De la Cruz", "EX@example.ru"})
	if len(fields) != 0 || got.FirstName != "Анна-Мария" || got.LastName != "De la Cruz" {
		t.Fatalf("got %+v errors %v", got, fields)
	}
	for _, name := range []string{"", "-", "-Анна", "Анна-", "Anna-М2", "Anna--Maria", "Li  Wei", "А - Б", "a\tb", "א", strings.Repeat("я", 101)} {
		_, fields := validateProfile(Profile{name, name, "anywhere"})
		if len(fields) != 3 {
			t.Errorf("%q: incomplete errors %v", name, fields)
		}
	}
	if !validName(strings.Repeat("Я", 100)) {
		t.Error("100 Cyrillic letters must fit")
	}
}

func TestPasswordRules(t *testing.T) {
	for _, valid := range []string{"пароль42", "1a! *---@!", strings.Repeat("Б", 127) + "0"} {
		if !validPassword(valid) {
			t.Error("valid password rejected")
		}
	}
	for _, invalid := range []string{"", "Пароль1", "password!", "1234567890!", strings.Repeat("Ж", 128) + "0"} {
		if validPassword(invalid) {
			t.Error("invalid password accepted")
		}
	}
}
