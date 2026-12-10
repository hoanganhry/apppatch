import SwiftUI

struct AnimatedAppBackground: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color(colorScheme == .dark
                    ? UIColor(red: 0.055, green: 0.055, blue: 0.075, alpha: 1)
                    : UIColor(red: 0.955, green: 0.955, blue: 0.965, alpha: 1))

                if reduceMotion {
                    backgroundSweep(proxy: proxy, progress: 0.32)
                } else {
                    TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                        let elapsed = timeline.date.timeIntervalSinceReferenceDate
                        let progress = (elapsed.truncatingRemainder(dividingBy: 8.0) / 8.0)
                        backgroundSweep(proxy: proxy, progress: progress)
                    }
                }
            }
        }
        .ignoresSafeArea()
    }

    @ViewBuilder
    private func backgroundSweep(proxy: GeometryProxy, progress: Double) -> some View {
        let diagonalWidth = max(proxy.size.width * 0.34, 140)
        let travel = proxy.size.width + diagonalWidth
        let x = -diagonalWidth + travel * progress

        ZStack {
            LinearGradient(
                colors: [
                    .clear,
                    (colorScheme == .dark ? Color.white : Color.white).opacity(colorScheme == .dark ? 0.018 : 0.24),
                    AppTheme.accent.opacity(colorScheme == .dark ? 0.105 : 0.09),
                    (colorScheme == .dark ? Color.white : Color.white).opacity(colorScheme == .dark ? 0.018 : 0.24),
                    .clear
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .frame(width: diagonalWidth, height: proxy.size.height * 1.7)
            .rotationEffect(.degrees(-28))
            .offset(x: x, y: proxy.size.height * 0.10)
            .blur(radius: 5)

            LinearGradient(
                colors: [.clear, AppTheme.accent.opacity(colorScheme == .dark ? 0.055 : 0.05), .clear],
                startPoint: .topTrailing,
                endPoint: .bottomLeading
            )
            .frame(width: diagonalWidth * 0.72, height: proxy.size.height * 1.5)
            .rotationEffect(.degrees(32))
            .offset(
                x: proxy.size.width - x * 0.72,
                y: -proxy.size.height * 0.12
            )
            .blur(radius: 8)
        }
        .allowsHitTesting(false)
    }
}

enum AppTheme {
    static let accent = Color(
        uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 1.00, green: 0.64, blue: 0.42, alpha: 1.00)
                : UIColor(red: 0.85, green: 0.42, blue: 0.20, alpha: 1.00)
        }
    )
    static let pageBackground = Color(uiColor: .systemBackground)
    static let consoleBackground = Color(uiColor: .secondarySystemBackground)
    static let pageInset: CGFloat = 16
    static let rowIconSize: CGFloat = 17
    static let rowIconFrame: CGFloat = 28
    static let fileRowIconSize: CGFloat = 17
    static let fileRowIconFrame: CGFloat = 30
    static let fileRowHeight: CGFloat = 60
    static let appIconSize: CGFloat = 32
    static let emptyIconSize: CGFloat = 30
    static let selectionIconSize: CGFloat = 18
    static let contentCardCornerRadius: CGFloat = 20
    static let contentCardInset: CGFloat = 16
    static let contentCardPadding: CGFloat = 16
}

struct AppCardBorder: View {
    var body: some View {
        RoundedRectangle(
            cornerRadius: AppTheme.contentCardCornerRadius,
            style: .continuous
        )
        .strokeBorder(
            Color(uiColor: .separator).opacity(0.22),
            lineWidth: 0.5
        )
        .accessibilityHidden(true)
    }
}

struct AppRowIcon: View {
    let systemName: String
    var tint: Color = AppTheme.accent
    var symbolSize: CGFloat = AppTheme.rowIconSize
    var frameSize: CGFloat = AppTheme.rowIconFrame

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(tint.opacity(0.12))
            Image(systemName: systemName)
                .font(.system(size: symbolSize, weight: .medium))
                .foregroundStyle(tint)
        }
        .frame(width: frameSize, height: frameSize)
        .accessibilityHidden(true)
    }
}

struct AppSearchField: View {
    @Binding var text: String
    let prompt: String
    let clearLabel: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)

            TextField(prompt, text: $text)
                .font(.body)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)

            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(clearLabel)
            }
        }
        .padding(.horizontal, 11)
        .frame(minHeight: 36)
        .background(
            Color(uiColor: .secondarySystemFill),
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
        .padding(.horizontal, AppTheme.pageInset)
        .padding(.vertical, 8)
        .background(.bar)
    }
}

struct AppLogo: View {
    var size: CGFloat = 44

    var body: some View {
        Group {
            if let icon = UIImage(named: "HoangXuanTuLogo")
                ?? UIImage(named: "AppIcon60x60")
                ?? Bundle.main.path(forResource: "AppIcon60x60@2x", ofType: "png").flatMap(UIImage.init(contentsOfFile:))
                ?? UIImage(named: "AppIcon") {
                Image(uiImage: icon)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "slider.horizontal.3")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(AppTheme.accent)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
        .accessibilityHidden(true)
    }
}
