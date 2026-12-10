import SwiftUI

struct AuthRoot: View {
    let flow: AuthFlow

    var body: some View {
        Group {
            switch flow.screen {
            case .restoring:
                VStack(spacing: 18) {
                    if let message = flow.message {
                        ErrorNote(text: message)
                        ActionButton(title: "Повторить", busy: flow.busy) {
                            Task { await flow.restore() }
                        }
                    } else {
                        ProgressView("Проверяем сессию")
                    }
                }
                .padding(32)
            case .welcome:
                WelcomeScreen(register: flow.startRegistration, login: flow.startLogin)
            case .registration:
                RegistrationScreen(flow: flow)
            case .password:
                PasswordScreen(flow: flow)
            case .login:
                LoginScreen(flow: flow)
            case .success:
                SuccessScreen(continueAction: flow.showHome)
            case .home:
                HomeScreen(flow: flow)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white.ignoresSafeArea())
        .task { await flow.restore() }
    }
}

private struct RegistrationScreen: View {
    @Bindable var flow: AuthFlow

    var body: some View {
        FormLayout(title: "Регистрация", step: 1, busy: flow.busy, back: flow.back) {
            FieldRow(title: "Имя", text: $flow.firstName, limit: 100, contentType: .givenName,
                     capitalizeWords: true, error: flow.errors[.firstName], identifier: "firstName")
            FieldRow(title: "Фамилия", text: $flow.lastName, limit: 100, contentType: .familyName,
                     capitalizeWords: true, error: flow.errors[.lastName], identifier: "lastName")
            FieldRow(title: "Почта или номер телефона", text: $flow.contact, limit: 255, contentType: .username,
                     keyboard: .emailAddress, error: flow.errors[.contact], identifier: "contact")
            if flow.contactTaken {
                Button("Войти", action: flow.startLogin)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("loginInstead")
            }
        } footer: {
            if let message = flow.message { ErrorNote(text: message) }
            ActionButton(title: "Далее", enabled: flow.canContinue, busy: flow.busy) {
                Task { await flow.checkContact() }
            }
            .accessibilityIdentifier("next")
        }
    }
}

private struct PasswordScreen: View {
    @Bindable var flow: AuthFlow

    var body: some View {
        FormLayout(title: "Регистрация", step: 2, busy: flow.busy, back: flow.back) {
            FieldRow(title: "Придумайте пароль", text: $flow.password, limit: 128, contentType: .newPassword,
                     secret: true, error: flow.errors[.password], identifier: "password")
            FieldRow(title: "Подтвердите пароль", text: $flow.confirmation, limit: 128, contentType: .newPassword,
                     secret: true, identifier: "confirmation")
            VStack(alignment: .leading, spacing: 7) {
                requirement("Минимум 8 символов", passed: flow.checks?.length)
                requirement("Есть буквы и цифры", passed: flow.checks?.lettersAndDigits)
                requirement("Пароли совпадают", passed: flow.checks?.matches)
            }
        } footer: {
            if let message = flow.message { ErrorNote(text: message) }
            ActionButton(title: "Создать аккаунт", enabled: flow.canRegister, busy: flow.busy) {
                Task { await flow.register() }
            }
            .accessibilityIdentifier("createAccount")
        }
    }

    private func requirement(_ title: String, passed: Bool?) -> some View {
        HStack(spacing: 6) {
            if let passed {
                Image(systemName: passed ? "checkmark.circle" : "xmark.circle")
                    .accessibilityHidden(true)
            }
            Text(title)
        }
        .font(.system(.subheadline, design: .rounded))
        .foregroundStyle(passed.map { $0 ? Palette.passed : Palette.error } ?? Palette.quiet)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(passed.map { $0 ? "Выполнено" : "Не выполнено" } ?? "Ещё не проверено")
    }
}

private struct LoginScreen: View {
    @Bindable var flow: AuthFlow

    var body: some View {
        FormLayout(title: "Вход", busy: flow.busy, back: flow.back) {
            FieldRow(title: "Почта или номер телефона", text: $flow.contact, limit: 255, contentType: .username,
                     keyboard: .emailAddress, error: flow.errors[.contact], identifier: "contact")
            FieldRow(title: "Пароль", text: $flow.password, limit: 128, contentType: .password,
                     secret: true, error: flow.errors[.password], identifier: "password")
        } footer: {
            if let message = flow.message { ErrorNote(text: message) }
            ActionButton(title: "Войти", enabled: flow.canLogin, busy: flow.busy) {
                Task { await flow.login() }
            }
            .accessibilityIdentifier("submitLogin")
        }
    }
}
