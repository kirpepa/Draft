import Foundation
import Observation

@MainActor @Observable
final class AuthFlow {
    enum Screen { case restoring, welcome, registration, password, login, success, home }
    enum Field { case firstName, lastName, contact, password }

    private let api: any AuthAPI
    private let tokens: any TokenStore

    private(set) var screen: Screen = .restoring
    private(set) var busy = false
    private(set) var message: String?
    private(set) var errors: [Field: String] = [:]
    private(set) var contactTaken = false
    private(set) var checks: PasswordChecks?

    var firstName = "" { didSet { edited(.firstName) } }
    var lastName = "" { didSet { edited(.lastName) } }
    var contact = "" { didSet { edited(.contact); contactTaken = false } }
    var password = "" { didSet { edited(.password); checks = nil } }
    var confirmation = "" { didSet { edited(.password); checks = nil } }

    init(api: any AuthAPI, tokens: any TokenStore) {
        self.api = api
        self.tokens = tokens
    }

    var canContinue: Bool {
        !FormRules.trimmed(firstName).isEmpty && !FormRules.trimmed(lastName).isEmpty && !contact.isEmpty
    }
    var canRegister: Bool { !password.isEmpty && !confirmation.isEmpty }
    var canLogin: Bool { !contact.isEmpty && !password.isEmpty }

    func restore() async {
        guard screen == .restoring, !busy else { return }
        busy = true
        message = nil
        defer { busy = false }
        do {
            guard let token = try tokens.read() else {
                go(to: .welcome)
                return
            }
            do {
                try await api.checkSession(token: token)
                go(to: .home)
            } catch APIError.unauthorized {
                try tokens.clear()
                go(to: .login)
                message = "Сессия истекла. Войдите снова."
            } catch {
                show(error, fallback: "Не удалось проверить сессию. Проверьте соединение и попробуйте ещё раз.")
            }
        } catch {
            message = "Не удалось открыть сессию в Связке ключей. Разблокируйте iPhone и повторите попытку."
        }
    }

    func startRegistration() {
        guard screen == .welcome, !busy else { return }
        resetForm()
        go(to: .registration)
    }

    func startLogin() {
        guard !busy, screen == .welcome || (screen == .registration && contactTaken) else { return }
        let previousContact = contactTaken ? contact : ""
        resetForm()
        contact = previousContact
        go(to: .login)
    }

    func back() {
        guard !busy else { return }
        switch screen {
        case .password: go(to: .registration)
        case .registration, .login:
            resetForm()
            go(to: .welcome)
        default: break
        }
    }

    func showHome() {
        guard screen == .success else { return }
        go(to: .home)
    }

    func checkContact() async {
        guard screen == .registration, canContinue, !busy else { return }
        clearFeedback()
        if !FormRules.validName(firstName) { errors[.firstName] = "Введите корректное имя" }
        if !FormRules.validName(lastName) { errors[.lastName] = "Введите корректную фамилию" }
        guard let normalized = validatedContact(), errors.isEmpty else { return }

        busy = true
        defer { busy = false }
        do {
            try await api.checkContact(firstName: FormRules.trimmed(firstName),
                                       lastName: FormRules.trimmed(lastName), contact: normalized)
            go(to: .password)
        } catch APIError.contactTaken {
            markTaken(normalized)
        } catch {
            show(error, fallback: "Не удалось проверить данные. Проверьте соединение и попробуйте еще раз")
        }
    }

    func register() async {
        guard screen == .password, canRegister, !busy else { return }
        message = nil
        let result = PasswordChecks(password, confirmation: confirmation)
        checks = result
        guard result.allPassed, let normalized = validatedContact() else { return }

        busy = true
        defer { busy = false }
        let credentials = Credentials(contact: normalized, password: password)
        do {
            let token = try await api.register(firstName: FormRules.trimmed(firstName),
                                               lastName: FormRules.trimmed(lastName),
                                               credentials: credentials)
            accept(token: token, destination: .success)
        } catch APIError.contactTaken {
            go(to: .registration)
            markTaken(normalized)
        } catch {
            show(error, fallback: "Не удалось создать аккаунт. Проверьте соединение и попробуйте еще раз")
        }
    }

    func login() async {
        guard screen == .login, canLogin, !busy else { return }
        clearFeedback()
        guard let normalized = validatedContact() else { return }
        busy = true
        defer { busy = false }
        do {
            let token = try await api.login(Credentials(contact: normalized, password: password))
            accept(token: token, destination: .home)
        } catch APIError.unauthorized {
            errors[.password] = "Неверная почта, номер телефона или пароль"
        } catch {
            show(error, fallback: "Не удалось войти. Проверьте соединение и попробуйте еще раз")
        }
    }

    func logout() async {
        guard screen == .home, !busy else { return }
        busy = true
        message = nil
        defer { busy = false }
        do {
            if let token = try tokens.read() {
                do { try await api.logout(token: token) }
                catch APIError.unauthorized { /* The server has already invalidated this session. */ }
                catch {
                    show(error, fallback: "Не удалось выйти. Проверьте соединение и попробуйте еще раз")
                    return
                }
            }
            try tokens.clear()
            resetForm()
            go(to: .welcome)
        } catch {
            message = "Не удалось удалить токен из Связки ключей. Попробуйте ещё раз."
        }
    }

    private func validatedContact() -> Contact? {
        do { return try Contact(contact) }
        catch let issue as Contact.FormatError { errors[.contact] = issue.rawValue }
        catch { errors[.contact] = Contact.FormatError.unknown.rawValue }
        return nil
    }

    private func markTaken(_ contact: Contact) {
        errors[.contact] = contact.takenMessage
        contactTaken = true
    }

    private func accept(token: String, destination: Screen) {
        let savedContact = contact
        resetForm()
        do {
            try tokens.save(token)
            go(to: destination)
        } catch {
            go(to: .login)
            contact = savedContact
            message = destination == .success
                ? "Аккаунт создан. Не удалось сохранить сессию на iPhone. Попробуйте войти."
                : "Не удалось сохранить сессию на iPhone. Попробуйте войти ещё раз."
        }
    }

    private func show(_ error: Error, fallback: String) {
        switch error {
        case APIError.setup:
            message = "Укажите адрес сервера в AUTH_API_BASE_URL в настройках проекта Xcode."
        case APIError.invalidResponse:
            message = "Ответ сервера имеет неожиданный формат. Проверьте версию API."
        case APIError.invalidRequest:
            message = "Сервер отклонил формат запроса. Проверьте версию приложения."
        case let APIError.rejected(fields):
            let fieldMap: [String: Field] = ["first_name": .firstName, "last_name": .lastName,
                                             "contact": .contact, "password": .password]
            let detailsRejected = ["first_name", "last_name", "contact"].contains { fields[$0] != nil }
            if screen == .password && detailsRejected { go(to: .registration) }
            for (key, value) in fields where !value.isEmpty {
                guard let field = fieldMap[key] else { continue }
                switch (screen, field) {
                case (.registration, .firstName), (.registration, .lastName), (.registration, .contact),
                     (.password, .password), (.login, .contact), (.login, .password):
                    errors[field] = value
                default: break
                }
            }
            message = errors.isEmpty ? "Проверьте введённые данные" : nil
        default:
            message = fallback
        }
    }

    private func edited(_ field: Field) {
        errors.removeValue(forKey: field)
        message = nil
    }

    private func clearFeedback() {
        message = nil
        errors = [:]
        contactTaken = false
        checks = nil
    }

    private func go(to next: Screen) {
        clearFeedback()
        screen = next
    }

    private func resetForm() {
        firstName = ""
        lastName = ""
        contact = ""
        password = ""
        confirmation = ""
    }
}
