import SwiftUI
import UIKit

enum Palette {
    static let blue = Color(red: 44/255, green: 104/255, blue: 196/255)
    static let inactive = Color(red: 161/255, green: 194/255, blue: 230/255)
    static let lavender = Color(red: 195/255, green: 179/255, blue: 242/255)
    static let yellow = Color(red: 250/255, green: 230/255, blue: 171/255)
    static let green = Color(red: 172/255, green: 223/255, blue: 169/255)
    static let surface = Color(white: 241/255)
    static let quiet = Color(red: 0.41, green: 0.38, blue: 0.36)
    static let error = Color(red: 0.69, green: 0.12, blue: 0.20)
    static let passed = Color(red: 0.12, green: 0.44, blue: 0.25)
}

struct ActionButton: View {
    let title: String
    var enabled = true
    var busy = false
    var secondary = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if busy { ProgressView().tint(.white).accessibilityHidden(true) }
                Text(title)
                    .font(.system(.headline, design: .rounded, weight: .medium))
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 56)
            .foregroundStyle(secondary ? Color.primary : .white)
            .background {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(secondary ? .white : (enabled || busy ? Palette.blue : Palette.inactive))
                    .shadow(color: .black.opacity(secondary ? 0.11 : 0), radius: 8, y: 2)
            }
        }
        .buttonStyle(.plain)
        .disabled(!enabled || busy)
        .accessibilityValue(busy ? "Загрузка" : "")
    }
}

struct FieldRow: View {
    let title: String
    @Binding var text: String
    let limit: Int
    var contentType: UITextContentType?
    var keyboard: UIKeyboardType = .default
    var capitalizeWords = false
    var secret = false
    var error: String?
    let identifier: String
    @State private var revealed = false

    private var limitedText: Binding<String> {
        Binding(get: { text }, set: { newValue in
            let limited = String(newValue.unicodeScalars.prefix(limit))
            if !limited.utf8.elementsEqual(text.utf8) { text = limited }
        })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(Palette.quiet)
                .accessibilityHidden(true)
            HStack(spacing: 4) {
                Group {
                    if secret && !revealed {
                        SecureField("", text: limitedText)
                    } else {
                        TextField("", text: limitedText)
                    }
                }
                .font(.system(.body, design: .rounded))
                .textInputAutocapitalization(capitalizeWords ? .words : .never)
                .autocorrectionDisabled()
                .textContentType(contentType)
                .keyboardType(keyboard)
                .submitLabel(.done)
                .accessibilityLabel(title)
                .accessibilityIdentifier(identifier)
                if secret {
                    Button {
                        revealed.toggle()
                    } label: {
                        Image(systemName: revealed ? "eye" : "eye.slash")
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Palette.quiet)
                    .accessibilityLabel((revealed ? "Скрыть" : "Показать") + " значение поля «" + title + "»")
                }
            }
            .padding(.leading, 14)
            .padding(.trailing, secret ? 4 : 14)
            .frame(minHeight: 56)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 15))
            .overlay {
                if error != nil {
                    RoundedRectangle(cornerRadius: 15).strokeBorder(Palette.error, lineWidth: 1)
                }
            }
            if let error { ErrorNote(text: error) }
        }
    }
}

struct ErrorNote: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(.footnote, design: .rounded))
            .foregroundStyle(Palette.error)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel("Ошибка. " + text)
    }
}

/// Keep the action near the bottom on a large screen and reachable by scrolling above the keyboard.
struct FormLayout<Fields: View, Footer: View>: View {
    let title: String
    var step: Int?
    let busy: Bool
    var back: () -> Void
    @ViewBuilder var fields: () -> Fields
    @ViewBuilder var footer: () -> Footer

    var body: some View {
        GeometryReader { area in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Button(action: back) {
                        Image(systemName: "chevron.left")
                            .font(.body.weight(.medium))
                            .frame(width: 44, height: 44)
                            .background(.white, in: Circle())
                            .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Назад")
                    .accessibilityIdentifier("back")
                    if let step {
                        HStack(spacing: 8) {
                            Capsule().fill(Palette.blue)
                            Capsule().fill(step == 2 ? Palette.blue : Color(white: 0.87))
                        }
                        .frame(height: 4)
                        .padding(.top, 18)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Шаг \(step) из 2")
                    }
                    Text(title)
                        .font(.system(.largeTitle, design: .rounded, weight: .medium))
                        .accessibilityAddTraits(.isHeader)
                        .padding(.top, 34)
                        .padding(.bottom, 22)
                    VStack(alignment: .leading, spacing: 16, content: fields)
                    Spacer(minLength: 30)
                    VStack(alignment: .leading, spacing: 12, content: footer)
                }
                .padding(.horizontal, 32)
                .padding(.vertical, 16)
                .frame(maxWidth: 520, minHeight: area.size.height, alignment: .topLeading)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
        }
        .disabled(busy)
    }
}

private struct Rosette: Shape {
    func path(in rect: CGRect) -> Path {
        let radius = min(rect.width, rect.height) / 2
        return Path { path in
            for index in 0..<240 {
                let angle = Double(index) * .pi / 120
                let r = radius * CGFloat(0.91 + 0.09 * cos(12 * angle))
                let point = CGPoint(x: rect.midX + r * CGFloat(cos(angle)),
                                    y: rect.midY + r * CGFloat(sin(angle)))
                if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            path.closeSubpath()
        }
    }
}

// The four shapes from the welcome and account-created mockups scale as a single composition.
struct TeamShapes: View {
    var celebration = false

    var body: some View {
        GeometryReader { area in
            let side = min(area.size.width, area.size.height)
            let tile = side * (celebration ? 0.37 : 0.485)
            let corner = tile * 0.085
            ZStack(alignment: .topLeading) {
                Rosette().fill(Palette.lavender)
                    .frame(width: tile * 0.94, height: tile * 0.94)
                    .offset(x: side * (celebration ? 0.17 : 0.015), y: side * (celebration ? 0.12 : 0.015))
                Circle().fill(Palette.yellow)
                    .frame(width: tile, height: tile)
                    .offset(x: side - tile)
                RoundedRectangle(cornerRadius: corner).fill(Palette.green)
                    .frame(width: tile, height: tile)
                    .rotationEffect(.degrees(celebration ? 24 : 0))
                    .offset(x: celebration ? side * 0.035 : 0, y: side - tile)
                RoundedRectangle(cornerRadius: corner).fill(Palette.blue)
                    .frame(width: tile, height: tile)
                    .offset(x: celebration ? side * 0.57 : side - tile,
                            y: celebration ? side * 0.49 : side - tile)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}
