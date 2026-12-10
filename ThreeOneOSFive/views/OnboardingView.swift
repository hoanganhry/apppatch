import SwiftUI

private struct DiagonalSweepModifier: ViewModifier {
    let cornerRadius: CGFloat
    let reverse: Bool
    @State private var moved = false

    func body(content: Content) -> some View {
        content
            .overlay {
                GeometryReader { proxy in
                    let sweepWidth = max(proxy.size.width * 0.72, 140)
                    let startX = reverse ? proxy.size.width * 0.75 : -proxy.size.width * 0.75
                    let endX = reverse ? -proxy.size.width * 0.75 : proxy.size.width * 0.75
                    let startY = reverse ? proxy.size.height * 0.75 : -proxy.size.height * 0.75
                    let endY = reverse ? -proxy.size.height * 0.75 : proxy.size.height * 0.75

                    LinearGradient(
                        colors: [
                            .clear,
                            .white.opacity(0.03),
                            .white.opacity(0.30),
                            .white.opacity(0.03),
                            .clear
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .frame(width: sweepWidth, height: proxy.size.height * 1.8)
                    .rotationEffect(.degrees(reverse ? -34 : 34))
                    .offset(
                        x: moved ? endX : startX,
                        y: moved ? endY : startY
                    )
                    .blur(radius: 1.2)
                    .animation(.easeInOut(duration: 3.0).repeatForever(autoreverses: true), value: moved)
                }
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .allowsHitTesting(false)
            }
            .onAppear { moved = true }
    }
}

private extension View {
    func diagonalSweep(cornerRadius: CGFloat = 17, reverse: Bool = false) -> some View {
        modifier(DiagonalSweepModifier(cornerRadius: cornerRadius, reverse: reverse))
    }
}

private enum SetupStep: Int, CaseIterable { case language, device, key }

struct OnboardingView: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(AppLanguage.storageKey) private var languageCode = AppLanguage.english.rawValue
    @State private var step: SetupStep = .language
    @State private var sessionID = UUID().uuidString
    @State private var deviceID = HoangXuanTuAccount.loadDeviceIdentifier()
    @State private var apiKey = HoangXuanTuAccount.loadAPIKey() ?? ""
    @State private var isWaitingForDevice = false
    @State private var isValidatingKey = false
    @State private var errorMessage: String?
    var onComplete: () -> Void

    private var language: AppLanguage { AppLanguage(rawValue: languageCode) ?? .english }
    private let ink = Color(red: 0.94, green: 0.93, blue: 0.87)
    private let accent = Color(red: 0.88, green: 0.20, blue: 0.27)

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 0) {
                brandHeader
                ScrollView(showsIndicators: false) {
                    Group {
                        switch step {
                        case .language: languagePage
                        case .device: devicePage
                        case .key: keyPage
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 26)
                    .padding(.bottom, 24)
                    .frame(maxWidth: 620)
                    .frame(maxWidth: .infinity)
                }
                footer
            }
        }
        .tint(ink)
        .environment(\.layoutDirection, language == .arabic ? .rightToLeft : .leftToRight)
        .onChange(of: scenePhase) { phase in
            if phase == .active, isWaitingForDevice { beginPolling() }
        }
    }

    private var brandHeader: some View {
        HStack(spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 13).stroke(.white.opacity(0.3), lineWidth: 1.5).frame(width: 66, height: 66)
                Text("Y").font(.system(size: 47, weight: .regular, design: .serif)).foregroundStyle(ink)
            }
            .diagonalSweep(cornerRadius: 13)
            VStack(alignment: .leading, spacing: 3) {
                Text("Tú bé bỏng")
                    .font(.system(size: 34, weight: .semibold, design: .serif))
                    .foregroundStyle(ink)
                Text("FFXC  /  PRIVATE EDITION")
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .tracking(1.2)
                    .foregroundStyle(.gray)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .padding(.top, 26)
        .padding(.bottom, 12)
    }

    private var languagePage: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text(language.text("onboarding.language_title"))
                .font(.system(size: 29, weight: .semibold, design: .serif))
                .foregroundStyle(ink)
            VStack(spacing: 0) {
                ForEach(AppLanguage.allCases) { option in
                    Button {
                        languageCode = option.rawValue
                    } label: {
                        HStack {
                            Text(option.displayName).font(.system(size: 19, weight: .medium))
                            Spacer()
                            if option.rawValue == languageCode {
                                ZStack {
                                    Circle().fill(ink)
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 18, weight: .bold))
                                        .foregroundStyle(.black)
                                }
                                .frame(width: 38, height: 38)
                                .transition(.opacity)
                            }
                        }
                        .foregroundStyle(option.rawValue == languageCode ? ink : Color.white.opacity(0.72))
                        .padding(.horizontal, 18).frame(minHeight: 66)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if option.id != AppLanguage.allCases.last?.id {
                        Rectangle().fill(.white.opacity(0.13)).frame(height: 0.5).padding(.leading, 18)
                    }
                }
            }
            .padding(8)
            .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 17))
            .overlay(RoundedRectangle(cornerRadius: 17).stroke(.white.opacity(0.2), lineWidth: 1))
            .diagonalSweep(cornerRadius: 17)
        }
    }

    private var devicePage: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(language.text("onboarding.device_title"))
                .font(.system(size: 29, weight: .semibold, design: .serif)).foregroundStyle(ink)

            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    Image(systemName: "number")
                        .font(.title2.bold()).foregroundStyle(accent)
                        .frame(width: 54, height: 54)
                        .background(accent.opacity(0.15), in: RoundedRectangle(cornerRadius: 14))
                    VStack(alignment: .leading, spacing: 5) {
                        Text(language.text("onboarding.device_label")).foregroundStyle(.white.opacity(0.65))
                        Text(deviceID.map(maskIdentifier) ?? language.text("onboarding.device_waiting"))
                            .font(.system(.body, design: .monospaced).weight(.semibold))
                            .foregroundStyle(deviceID == nil ? .gray : .green)
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }
                    Spacer(minLength: 0)
                }

                Button(action: getDeviceID) {
                    HStack(spacing: 10) {
                        if isWaitingForDevice { ProgressView().tint(.black) }
                        else { Image(systemName: "arrow.down.to.line") }
                        Text(language.text(deviceID == nil ? "onboarding.device_get" : "onboarding.device_get_again"))
                    }
                    .font(.headline).foregroundStyle(.black)
                    .frame(maxWidth: .infinity, minHeight: 58)
                    .background(ink, in: RoundedRectangle(cornerRadius: 13))
                    .diagonalSweep(cornerRadius: 13, reverse: true)
                }
                .disabled(isWaitingForDevice)
                .buttonStyle(.plain)

                if isWaitingForDevice {
                    Text(language.text("onboarding.device_open_hint"))
                        .font(.footnote).foregroundStyle(.white.opacity(0.58))
                }
                errorText
            }
            .padding(16)
            .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 17))
            .overlay(RoundedRectangle(cornerRadius: 17).stroke(.white.opacity(0.2), lineWidth: 1))
            .diagonalSweep(cornerRadius: 17, reverse: true)
        }
    }

    private var keyPage: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    Image(systemName: "key.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(width: 44, height: 44)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))

                    SecureField(language.text("onboarding.key_placeholder"), text: $apiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .foregroundStyle(.white)
                        .frame(height: 58)
                }
                .padding(.horizontal, 12)
                .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 13))
                .overlay(RoundedRectangle(cornerRadius: 13).stroke(.white.opacity(0.24), lineWidth: 1))
                .diagonalSweep(cornerRadius: 13)

                errorText

                Button(action: validateKey) {
                    HStack(spacing: 12) {
                        if isValidatingKey { ProgressView().tint(.black) }
                        else { Image(systemName: "lock.fill") }
                        Text(language.text("onboarding.validate").uppercased())
                    }
                    .font(.system(size: 19, weight: .semibold)).foregroundStyle(.black)
                    .frame(maxWidth: .infinity, minHeight: 62)
                    .background(ink, in: RoundedRectangle(cornerRadius: 15))
                    .diagonalSweep(cornerRadius: 15, reverse: true)
                }
                .disabled(isValidatingKey || deviceID == nil || apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(16)
            .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 17))
            .overlay(RoundedRectangle(cornerRadius: 17).stroke(.white.opacity(0.2), lineWidth: 1))
            .diagonalSweep(cornerRadius: 17, reverse: false)
        }
    }

    @ViewBuilder private var errorText: some View {
        if let errorMessage {
            Text(errorMessage).font(.footnote).foregroundStyle(Color(red: 1, green: 0.4, blue: 0.4))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var footer: some View {
        VStack(spacing: 12) {
            if step != .language {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        step = step == .key ? .device : .language
                    }
                    errorMessage = nil
                } label: {
                    Text(language.text("onboarding.back")).font(.subheadline).foregroundStyle(.white.opacity(0.65)).frame(maxWidth: .infinity).padding(.vertical, 5)
                }.buttonStyle(.plain)
            }

            if step == .language {
                Button(action: continueForward) {
                    Text(language.text("onboarding.continue"))
                        .font(.system(size: 19, weight: .semibold)).foregroundStyle(.black)
                        .frame(maxWidth: .infinity, minHeight: 62)
                        .background(ink, in: RoundedRectangle(cornerRadius: 15))
                        .diagonalSweep(cornerRadius: 15)
                }
            } else if step == .device {
                Button {
                    errorMessage = nil
                    withAnimation(.easeInOut(duration: 0.2)) { step = .key }
                } label: {
                    Text(language.text("onboarding.continue"))
                        .font(.system(size: 19, weight: .semibold)).foregroundStyle(.black)
                        .frame(maxWidth: .infinity, minHeight: 62)
                        .background(ink, in: RoundedRectangle(cornerRadius: 15))
                        .diagonalSweep(cornerRadius: 15, reverse: true)
                }
                .disabled(deviceID == nil)
                .opacity(deviceID == nil ? 0.5 : 1)
            }
        }
        .padding(.horizontal, 24).padding(.top, 12).padding(.bottom, 10)
        .frame(maxWidth: 620).frame(maxWidth: .infinity)
    }

    private func continueForward() {
        errorMessage = nil
        withAnimation(.easeInOut(duration: 0.2)) { step = .device }
    }

    private func getDeviceID() {
        do {
            let url = try HoangXuanTuAccount.deviceRegistrationURL(sessionID: sessionID)
            isWaitingForDevice = true
            errorMessage = nil
            openURL(url)
            beginPolling()
        } catch { errorMessage = error.localizedDescription }
    }

    private func beginPolling() {
        guard isWaitingForDevice else { return }
        Task {
            for _ in 0..<180 {
                if Task.isCancelled { return }
                do {
                    if let value = try await HoangXuanTuAccount.capturedDeviceIdentifier(sessionID: sessionID) {
                        await MainActor.run {
                            deviceID = value
                            isWaitingForDevice = false
                            errorMessage = nil
                            withAnimation(.easeInOut(duration: 0.2)) { step = .key }
                        }
                        return
                    }
                } catch { /* Keep polling while the registration page completes. */ }
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
            await MainActor.run { isWaitingForDevice = false; errorMessage = language.text("onboarding.device_timeout") }
        }
    }

    private func validateKey() {
        guard deviceID != nil else { errorMessage = language.text("onboarding.device_description"); return }
        isValidatingKey = true
        errorMessage = nil
        Task {
            do {
                let info = try await HoangXuanTuAccount.validateAPIKey(apiKey)
                await MainActor.run {
                    isValidatingKey = false
                    guard info.isActive else {
                        try? HoangXuanTuAccount.deleteAPIKey()
                        errorMessage = language.text("onboarding.key_inactive")
                        return
                    }
                    onComplete()
                }
            } catch {
                await MainActor.run { isValidatingKey = false; errorMessage = error.localizedDescription }
            }
        }
    }

    private func maskIdentifier(_ value: String) -> String {
        guard value.count > 12 else { return value }
        return "\(value.prefix(6))…\(value.suffix(6))"
    }
}

enum OnboardingStore {
    static let setupCompletedKey = "onboarding.accountSetup.v2"
    static func shouldShow() -> Bool {
#if targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("--skip-onboarding") { return false }
        if ProcessInfo.processInfo.arguments.contains("--reset-onboarding") { return true }
#endif
        return !UserDefaults.standard.bool(forKey: setupCompletedKey)
            || !HoangXuanTuAccount.hasCompletedActivation
    }

    static func shouldValidateStoredActivation() -> Bool {
#if targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("--skip-onboarding") { return false }
#endif
        return !shouldShow() && HoangXuanTuAccount.hasCompletedActivation
    }

    static func markCompleted() {
        UserDefaults.standard.set(true, forKey: setupCompletedKey)
    }
}
