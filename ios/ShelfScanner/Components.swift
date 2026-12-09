import SwiftUI

/// The app's little gradient logo mark (used on the home hero).
struct LogoMark: View {
    var size: CGFloat = 76
    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
            .fill(Theme.homeGradient)
            .frame(width: size, height: size)
            .overlay(
                Image(systemName: "books.vertical.fill")
                    .font(.system(size: size * 0.46, weight: .semibold))
                    .foregroundStyle(.white)
            )
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                    .strokeBorder(.white.opacity(0.18), lineWidth: 1)
            )
            .shadow(color: Theme.accent.opacity(0.45), radius: 18, y: 10)
    }
}

/// Rounded search field with a clear (✕) button.
struct SearchField: View {
    @Binding var text: String
    var placeholder: String = "Search for a book title"
    @FocusState.Binding var focused: Bool
    var onSubmit: () -> Void = {}

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField(placeholder, text: $text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focused)
                .submitLabel(.search)
                .onSubmit(onSubmit)
            if !text.isEmpty {
                Button {
                    text = ""
                    Haptics.tap()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .transition(.scale.combined(with: .opacity))
            }
        }
        .font(.body)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(.ultraThinMaterial,
                    in: RoundedRectangle(cornerRadius: Theme.Radius.field, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.field, style: .continuous)
                .strokeBorder(.white.opacity(0.12), lineWidth: 1)
        )
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: text.isEmpty)
    }
}

/// Small status capsule with a pulsing dot.
struct StatusPill: View {
    let text: String
    var found: Bool = false
    @State private var pulse = false

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(found ? Theme.success : .white)
                .frame(width: 8, height: 8)
                .opacity(pulse ? 0.35 : 1)
            Text(text)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.12), lineWidth: 1))
        .onAppear {
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
    }
}

/// Decorative viewfinder corner brackets for the idle camera state.
struct ViewfinderFrame: View {
    var body: some View {
        Canvas { context, size in
            let inset: CGFloat = 26
            let len: CGFloat = 34
            let color = Color.white.opacity(0.5)
            let style = StrokeStyle(lineWidth: 4, lineCap: .round)
            func corner(_ p: CGPoint, _ dx: CGFloat, _ dy: CGFloat) {
                var path = Path()
                path.move(to: CGPoint(x: p.x, y: p.y + dy * len))
                path.addLine(to: p)
                path.addLine(to: CGPoint(x: p.x + dx * len, y: p.y))
                context.stroke(path, with: .color(color), style: style)
            }
            corner(CGPoint(x: inset, y: inset), 1, 1)
            corner(CGPoint(x: size.width - inset, y: inset), -1, 1)
            corner(CGPoint(x: inset, y: size.height - inset), 1, -1)
            corner(CGPoint(x: size.width - inset, y: size.height - inset), -1, -1)
        }
        .allowsHitTesting(false)
    }
}

/// A round icon button used for camera chrome (stop, diagnostics, etc.).
struct CircleIconButton: View {
    let systemName: String
    var tint: Color = .white
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            Image(systemName: systemName)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 44, height: 44)
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.12), lineWidth: 1))
        }
    }
}
