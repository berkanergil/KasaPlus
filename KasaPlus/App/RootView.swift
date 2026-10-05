import SwiftUI
import SwiftData

/// Uygulamanın giriş noktası: oturum durumuna ve uygulama kilidine göre
/// doğru ekranı gösterir.
struct RootView: View {

    @Environment(AppleAuthService.self) private var authService
    @Environment(BiometricLockService.self) private var lockService
    @Environment(ExchangeRateService.self) private var exchangeRates
    @Environment(AppSettings.self) private var settings
    @Environment(NotificationService.self) private var notificationService
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase

    @State private var session: AppSession?
    @State private var isRestoringSession = true

    var body: some View {
        ZStack {
            content
                .blur(radius: lockService.isLocked ? 24 : 0)
                .allowsHitTesting(!lockService.isLocked)

            if lockService.isLocked {
                LockedView()
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: lockService.isLocked)
        .task {
            await bootstrap()
        }
        .onChange(of: authService.currentUser) { _, newUser in
            rebuildSession(for: newUser)
        }
        // Apple Watch özetini güncel tut
        .onChange(of: session?.dataVersion) { _, _ in WatchSyncService.shared.pushSnapshot() }
        .onChange(of: settings.mainCurrency) { _, _ in WatchSyncService.shared.pushSnapshot() }
        .onChange(of: settings.defaultEntryCurrency) { _, _ in WatchSyncService.shared.pushSnapshot() }
        .onChange(of: settings.language) { _, _ in WatchSyncService.shared.pushSnapshot() }
        .onChange(of: exchangeRates.snapshot) { _, _ in WatchSyncService.shared.pushSnapshot() }
        .onChange(of: scenePhase) { _, newPhase in
            guard newPhase == .active else { return }
            // iCloud'dan gelen profiller ve profili olmayan eski kayıtlar
            session?.refreshProfilesAfterSync()
            Task {
                await exchangeRates.refreshIfNeeded()
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if isRestoringSession {
            LaunchPlaceholderView()
        } else if let session {
            MainTabView()
                .environment(session)
        } else {
            SignInView()
        }
    }

    private func bootstrap() async {
        lockService.applicationDidLaunch()
        await authService.restoreSession()
        #if DEBUG
        if ScreenshotSeeder.isRequested {
            authService.signInForScreenshots()
        } else if ScreenshotSeeder.isSignInRequested {
            authService.signOut()
        }
        #endif
        rebuildSession(for: authService.currentUser)
        #if DEBUG
        if ScreenshotSeeder.isRequested, let session {
            ScreenshotSeeder.seed(session: session, context: modelContext)
        }
        #endif
        isRestoringSession = false

        await exchangeRates.refreshIfNeeded()
        await notificationService.refreshAuthorizationStatus()
        session?.scheduleReminders()
    }

    private func rebuildSession(for user: AuthenticatedUser?) {
        defer { attachWatchSync() }
        guard let user else {
            session = nil
            return
        }
        if session?.user.id != user.id {
            session = AppSession(
                user: user,
                modelContext: modelContext,
                notificationService: notificationService
            )
        }
    }

    private func attachWatchSync() {
        WatchSyncService.shared.attach(session: session, settings: settings) { [exchangeRates, settings] in
            CurrencyConverter(snapshot: exchangeRates.snapshot, mainCurrency: settings.mainCurrency)
        }
    }
}

/// Oturum geri yüklenirken görünen kısa geçiş ekranı.
private struct LaunchPlaceholderView: View {
    var body: some View {
        VStack(spacing: 16) {
            AppLogoMark(size: 72)
            ProgressView()
                .controlSize(.small)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))
    }
}

/// Uygulama logosu (uygulama ikonuyla aynı kasa görseli) — giriş, açılış ve kilit
/// ekranlarında kullanılır. Köşeler iOS ikon oranında yuvarlatılır.
struct AppLogoMark: View {
    var size: CGFloat = 64

    var body: some View {
        Image("AppLogo")
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous))
            .accessibilityHidden(true)
    }
}
