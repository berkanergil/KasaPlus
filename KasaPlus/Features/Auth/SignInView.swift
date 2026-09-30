import SwiftUI
import AuthenticationServices

/// Karşılama ve Apple ile giriş ekranı (PRD 4).
struct SignInView: View {

    @Environment(AppleAuthService.self) private var authService
    @Environment(\.colorScheme) private var colorScheme

    @State private var errorMessage: String?
    @State private var isWorking = false
    @State private var hasAppeared = false

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 24)

            hero

            Spacer(minLength: 28)

            features
                .frame(maxWidth: 440)
                .padding(.horizontal, 24)
                .opacity(hasAppeared ? 1 : 0)
                .offset(y: hasAppeared ? 0 : 16)

            Spacer(minLength: 28)

            actions
                .frame(maxWidth: 440)
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(background)
        .onAppear {
            withAnimation(.spring(response: 0.7, dampingFraction: 0.8)) { hasAppeared = true }
        }
    }

    // MARK: - Bölümler

    private var hero: some View {
        VStack(spacing: 22) {
            AppLogoMark(size: 124)
                .shadow(color: .black.opacity(0.28), radius: 24, y: 14)
                .scaleEffect(hasAppeared ? 1 : 0.85)
                .opacity(hasAppeared ? 1 : 0)

            VStack(spacing: 8) {
                Text("Kasa+")
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                Text("Günlük gelir ve giderlerinizi\nsaniyeler içinde kaydedin.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
    }

    private var features: some View {
        VStack(alignment: .leading, spacing: 0) {
            FeatureRow(
                icon: "bolt.fill",
                tint: AppTheme.Brand.blue,
                title: L10n.text("Hızlı kayıt"),
                detail: L10n.text("Gelir veya gideri iki dokunuşla ekleyin.")
            )
            Divider().padding(.leading, 62)
            FeatureRow(
                icon: "chart.bar.fill",
                tint: AppTheme.Brand.green,
                title: L10n.text("Net raporlar"),
                detail: L10n.text("Haftalık, aylık ve yıllık kırılımlar.")
            )
            Divider().padding(.leading, 62)
            FeatureRow(
                icon: "icloud.fill",
                tint: AppTheme.Brand.orange,
                title: L10n.text("İnternetsiz çalışır"),
                detail: L10n.text("Veriler cihazınızda; bağlantı gelince yedeklenir.")
            )
        }
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    private var actions: some View {
        VStack(spacing: 12) {
            SignInWithAppleButton(.signIn) { request in
                request.requestedScopes = [.fullName, .email]
                request.nonce = authService.prepareNonce()
            } onCompletion: { result in
                handle(result)
            }
            .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
            // Düğme stil değişikliğini kendiliğinden yansıtmıyor; tema değişince yeniden kurulur.
            .id(colorScheme)
            .frame(height: 54)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .disabled(isWorking)

            #if DEBUG
            if !ScreenshotSeeder.isSignInRequested {
                Button("Geliştirme modunda devam et") {
                    authService.signInForDevelopment()
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
            #endif

            if let errorMessage {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(AppTheme.expense)
                    .multilineTextAlignment(.center)
            }

            Label {
                Text("Verileriniz cihazınızda saklanır ve yalnızca sizin hesabınıza yedeklenir.")
            } icon: {
                Image(systemName: "lock.shield.fill")
            }
            .font(.caption2)
            .foregroundStyle(.tertiary)
            .multilineTextAlignment(.center)
            .padding(.top, 4)
        }
    }

    /// Wallet renklerinde, ikonun arkasında yumuşak bir ışıma.
    private var background: some View {
        ZStack {
            Color(.systemGroupedBackground)
            GeometryReader { proxy in
                let width = proxy.size.width
                ZStack {
                    Circle().fill(AppTheme.Brand.blue).frame(width: width * 0.55).offset(x: -width * 0.22, y: -30)
                    Circle().fill(AppTheme.Brand.yellow).frame(width: width * 0.45).offset(x: width * 0.2, y: -60)
                    Circle().fill(AppTheme.Brand.green).frame(width: width * 0.5).offset(x: width * 0.05, y: 40)
                    Circle().fill(AppTheme.Brand.red).frame(width: width * 0.35).offset(x: width * 0.3, y: 50)
                }
                .frame(width: width, height: proxy.size.height * 0.45)
                .blur(radius: 70)
                .opacity(colorScheme == .dark ? 0.35 : 0.25)
            }
        }
        .ignoresSafeArea()
    }

    private func handle(_ result: Result<ASAuthorization, Error>) {
        switch result {
        case .success(let authorization):
            isWorking = true
            Task {
                do {
                    try await authService.signIn(with: authorization)
                    errorMessage = nil
                } catch {
                    errorMessage = error.localizedDescription
                }
                isWorking = false
            }
        case .failure(let error):
            // Kullanıcı iptal ettiyse hata göstermeye gerek yok.
            if (error as? ASAuthorizationError)?.code == .canceled {
                errorMessage = nil
            } else {
                errorMessage = L10n.format("Giriş tamamlanamadı: %@", error.localizedDescription)
            }
        }
    }
}

private struct FeatureRow: View {
    let icon: String
    let tint: Color
    let title: String
    let detail: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(tint.gradient, in: RoundedRectangle(cornerRadius: 9, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }
}

#Preview {
    SignInView()
        .environment(AppleAuthService())
}
