import SwiftUI

struct WelcomeScreen: View {
    let register: () -> Void
    let login: () -> Void

    var body: some View {
        GeometryReader { area in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Spacer(minLength: 24)
                    Text("Организуем твою работу в команде?")
                        .font(.system(.largeTitle, design: .rounded, weight: .medium))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    VStack(spacing: 12) {
                        ActionButton(title: "Зарегистрироваться", action: register)
                            .accessibilityIdentifier("startRegister")
                        ActionButton(title: "Войти", secondary: true, action: login)
                            .accessibilityIdentifier("startLogin")
                    }
                    .padding(.top, 24)
                    Spacer(minLength: 40)
                    TeamShapes()
                        .frame(maxWidth: 350)
                        .frame(maxWidth: .infinity)
                    Spacer(minLength: 28)
                }
                .padding(.horizontal, 34)
                .frame(maxWidth: 500, minHeight: area.size.height)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

struct SuccessScreen: View {
    let continueAction: () -> Void

    var body: some View {
        GeometryReader { area in
            ScrollView {
                VStack(spacing: 14) {
                    Spacer(minLength: 44)
                    TeamShapes(celebration: true).frame(width: 142, height: 142)
                    Text("Аккаунт создан!")
                        .font(.system(.title, design: .rounded, weight: .medium))
                        .accessibilityAddTraits(.isHeader)
                        .padding(.top, 22)
                    Text("Теперь можно создать свой первый проект")
                        .font(.system(.body, design: .rounded))
                        .foregroundStyle(Palette.quiet)
                        .frame(maxWidth: 235)
                    Spacer(minLength: 36)
                    ActionButton(title: "Перейти на главную", action: continueAction)
                        .accessibilityIdentifier("openHome")
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
                .padding(.bottom, 16)
                .frame(maxWidth: 500, minHeight: area.size.height)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

struct HomeScreen: View {
    let flow: AuthFlow

    var body: some View {
        GeometryReader { area in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack {
                        Text("Главная")
                            .font(.system(.largeTitle, design: .rounded, weight: .medium))
                            .accessibilityAddTraits(.isHeader)
                        Spacer()
                        Menu {
                            Button("Выйти из аккаунта", role: .destructive) {
                                Task { await flow.logout() }
                            }
                        } label: {
                            Image(systemName: "person.crop.circle")
                                .font(.title)
                                .foregroundStyle(Palette.quiet)
                                .frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("Аккаунт")
                        .accessibilityIdentifier("accountMenu")
                        .disabled(flow.busy)
                    }
                    Text("Все проекты")
                        .font(.system(.headline, design: .rounded))
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 32)
                    VStack(spacing: 14) {
                        Image(systemName: "folder.fill")
                            .font(.system(size: 66))
                            .foregroundStyle(Palette.yellow)
                            .accessibilityHidden(true)
                        Text("Пока нет проектов")
                            .font(.system(.title3, design: .rounded, weight: .medium))
                            .accessibilityIdentifier("emptyProjects")
                    }
                    .frame(maxWidth: .infinity)
                    Spacer(minLength: 32)
                    if flow.busy { ProgressView("Выходим из аккаунта") }
                    if let message = flow.message { ErrorNote(text: message) }
                }
                .padding(32)
                .frame(maxWidth: 520, minHeight: area.size.height)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}
