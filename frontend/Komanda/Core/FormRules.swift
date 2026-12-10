import Foundation

struct Contact: Decodable, Equatable, Sendable {
    enum CodingKeys: String, CodingKey { case kind = "type", value }

    enum Kind: String, Codable, Sendable { case email, phone }

    let kind: Kind
    let value: String

    enum FormatError: String, Error {
        case email = "Введите корректную почту"
        case phone = "Введите корректный номер телефона"
        case unknown = "Введите корректную почту или телефон"
    }

    init(_ input: String) throws {
        if input.contains("@") {
            let pattern = #"[A-Za-z0-9_-]+(?:\.[A-Za-z0-9_-]+)*@(?:[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?\.)+[A-Za-z]{2,}"#
            guard input.count <= 255, FormRules.matches(input, pattern: pattern) else {
                throw FormatError.email
            }
            kind = .email
            value = input.lowercased()
        } else if input.hasPrefix("+7") || input.hasPrefix("7") || input.hasPrefix("8") {
            guard FormRules.matches(input, pattern: #"(?:\+7|7|8)9[0-9]{9}"#) else {
                throw FormatError.phone
            }
            kind = .phone
            value = "+7" + input.suffix(10)
        } else {
            throw FormatError.unknown
        }
    }

    var takenMessage: String {
        kind == .email ? "Аккаунт с этой почтой уже существует" : "Аккаунт с этим номером уже существует"
    }
}

enum FormRules {
    static func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: CharacterSet(charactersIn: " ")).precomposedStringWithCanonicalMapping
    }

    static func matches(_ text: String, pattern: String) -> Bool {
        text.range(of: #"\A"# + pattern + #"\z"#, options: .regularExpression) != nil
    }

    static func validName(_ input: String) -> Bool {
        let name = trimmed(input)
        let letters = #"[\p{Latin}\p{Cyrillic}]"#
        return (1...100).contains(name.unicodeScalars.count)
            && name.allSatisfy { $0.isLetter || $0 == " " || $0 == "-" }
            && matches(name,
                       pattern: letters + "+(?:[ -]" + letters + "+)*")
    }
}

struct PasswordChecks: Equatable {
    let length: Bool
    let lettersAndDigits: Bool
    let matches: Bool

    init(_ password: String, confirmation: String) {
        length = (8...128).contains(password.unicodeScalars.count)
        lettersAndDigits = password.unicodeScalars.contains { Character(String($0)).isLetter }
            && password.unicodeScalars.contains(where: CharacterSet.decimalDigits.contains)
        // The API receives the original bytes. Compare those same bytes for confirmation.
        matches = !password.isEmpty && password.utf8.elementsEqual(confirmation.utf8)
    }

    var allPassed: Bool { length && lettersAndDigits && matches }
}
