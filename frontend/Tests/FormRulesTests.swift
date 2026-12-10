import XCTest
@testable import Komanda

final class FormRulesTests: XCTestCase {
    func testNamesAllowCompoundLatinAndCyrillicWords() {
        for name in [" Анна-Мария ", "Иван Петров", "Élodie", "Ёлкин", "A"] {
            XCTAssertTrue(FormRules.validName(name), name)
        }
        for name in ["", "  ", "---", "-Анна", "Анна-", "Анна--Мария", "Иван7", "А  Б",
                     "Игорь!", String(repeating: "я", count: 101)] {
            XCTAssertFalse(FormRules.validName(name), name)
        }
    }

    func testAllThreePhonePrefixesAndEmailCaseNormalize() throws {
        for input in ["89991234567", "79991234567", "+79991234567"] {
            let contact = try Contact(input)
            XCTAssertEqual(contact.kind, .phone)
            XCTAssertEqual(contact.value, "+79991234567")
        }
        XCTAssertEqual(try Contact("Anna.Ivanova_2@MAIL.RU").value, "anna.ivanova_2@mail.ru")
    }

    func testInvalidContactsDistinguishTheFieldErrors() {
        let cases: [(String, Contact.FormatError)] = [
            ("anna..a@mail.ru", .email), ("x@-mail.ru", .email), ("x@m.c", .email),
            ("x@a..ru", .email), ("юля@mail.ru", .email), ("x@b.ru ", .email),
            ("8 9991234567", .phone), ("+799912345678", .phone), ("+74991234567", .phone),
            ("89991234567\n", .phone), ("123", .unknown), ("username", .unknown)
        ]
        for (input, expected) in cases {
            XCTAssertThrowsError(try Contact(input)) { XCTAssertEqual($0 as? Contact.FormatError, expected) }
        }
    }

    func testPasswordLengthMatchesTheServersUnicodeScalarCount() {
        let exactlyEight = "a1" + String(repeating: "e\u{301}", count: 3)
        XCTAssertEqual(exactlyEight.unicodeScalars.count, 8)
        XCTAssertTrue(PasswordChecks(exactlyEight, confirmation: exactlyEight).allPassed)
        XCTAssertFalse(PasswordChecks(exactlyEight, confirmation: exactlyEight.precomposedStringWithCanonicalMapping).matches)
        let tooLong = "a1" + String(repeating: "e\u{301}", count: 64)
        XCTAssertFalse(PasswordChecks(tooLong, confirmation: tooLong).length)
    }

    func testIndependentPasswordChecksAndBoundaries() {
        let checks = PasswordChecks("12345678", confirmation: "12345678")
        XCTAssertTrue(checks.length)
        XCTAssertFalse(checks.lettersAndDigits)
        XCTAssertTrue(checks.matches)
        XCTAssertTrue(PasswordChecks("Тест1234", confirmation: "Тест1234").allPassed)
        XCTAssertFalse(PasswordChecks("valid123", confirmation: "Valid123").matches)
        XCTAssertFalse(PasswordChecks("ab1", confirmation: "ab1").length)
        XCTAssertFalse(PasswordChecks(String(repeating: "a", count: 129), confirmation: "").length)
    }
}
