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
    @State private var showsSplash = Self.splashEnabled

    /// Ekran görüntüsü kipinde açılış animasyonu gösterilmez.
    private static var splashEnabled: Bool {
        #if DEBUG
        return !ScreenshotSeeder.isRequested && !ScreenshotSeeder.isSignInRequested
        #else
        return true
        #endif
    }

    var body: some View {
        ZStack {
            content
                .blur(radius: lockService.isLocked ? 24 : 0)
                .allowsHitTesting(!lockService.isLocked)

            if lockService.isLocked {
                LockedView()
                    .transition(.opacity)
            }

            // Açılış animasyonu; bitince içerik yumuşakça öne çıkar.
            if showsSplash {
                SplashView(isReady: !isRestoringSession) {
                    withAnimation(.easeOut(duration: 0.35)) { showsSplash = false }
                }
                .transition(.opacity.combined(with: .scale(scale: 1.06)))
                .zIndex(1)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: lockService.isLocked)
        // Yeni sürüm: yalnızca kullanıcı onaylarsa App Store açılır.
        .alert(
            "Yeni sürüm hazır",
            isPresented: Binding(
                get: { AppUpdateChecker.shared.availableUpdate != nil && !showsSplash && !lockService.isLocked },
                // Kapatma düğmelerin işi: sıra belirsiz olduğundan burada temizlenmez.
                set: { _ in }
            ),
            presenting: AppUpdateChecker.shared.availableUpdate
        ) { _ in
            Button("Güncelle") { AppUpdateChecker.shared.openStore() }
            Button("Sonra", role: .cancel) { AppUpdateChecker.shared.postpone() }
        } message: { update in
            Text(L10n.format("Kasa+ %@ App Store'da. Yeni özellikler ve düzeltmeler için güncellemenizi öneririz.", update.version))
        }
        .task {
            await bootstrap()
        }
        .onChange(of: authService.currentUser) { _, newUser in
            rebuildSession(for: newUser)
        }
        // Veri değişince: Watch ve widget özeti, bütçe uyarıları, haftalık özet
        .onChange(of: session?.dataVersion) { _, _ in dataDidChange() }
        // Etkin profilin para birimi tüm ekranlarda ana para birimi olur.
        .onChange(of: session?.activeProfileCurrency) { _, currency in
            settings.profileCurrencyOverride = currency
        }
        .onChange(of: settings.weeklySummaryEnabled) { _, _ in scheduleWeeklySummary() }
        // Widget ve Kontrol Merkezi bağlantıları: kasaplus://add/expense
        .onOpenURL { url in QuickAddRouter.shared.handle(url) }
        .onChange(of: settings.mainCurrency) { _, _ in WatchSyncService.shared.pushSnapshot() }
        .onChange(of: settings.defaultEntryCurrency) { _, _ in WatchSyncService.shared.pushSnapshot() }
        .onChange(of: settings.language) { _, _ in WatchSyncService.shared.pushSnapshot() }
        .onChange(of: exchangeRates.snapshot) { _, _ in WatchSyncService.shared.pushSnapshot() }
        .onChange(of: scenePhase) { _, newPhase in
            guard newPhase == .active else { return }
            // Gönderilmemiş değişiklik varsa iCloud eşitlemesini kendiliğinden dene.
            CloudSyncMonitor.shared.appDidBecomeActive()
            // App Store'da yeni sürüm varsa kullanıcıya sor.
            AppUpdateChecker.shared.checkIfNeeded()
            // iCloud'dan gelen profiller ve profili olmayan eski kayıtlar
            session?.refreshProfilesAfterSync()
            // Eylem Düğmesi / Kontrol Merkezi'nden gelen yeni kayıt isteği
            QuickAddRouter.shared.consumePendingRequest()
            Task {
                await exchangeRates.refreshIfNeeded()
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if PersistenceController.didFailToOpenStore {
            StoreUnavailableView()
        } else if isRestoringSession {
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
        AppUpdateChecker.shared.checkIfNeeded()

        await exchangeRates.refreshIfNeeded()
        await notificationService.refreshAuthorizationStatus()
        session?.scheduleReminders()
        evaluateBudgets()
        scheduleWeeklySummary()
    }

    /// Profilin para birimine (`nil`: varsayılan) çeviren dönüştürücü.
    private func converter(for currency: Currency?) -> CurrencyConverter {
        CurrencyConverter(snapshot: exchangeRates.snapshot, mainCurrency: currency ?? settings.defaultMainCurrency)
    }

    private func dataDidChange() {
        WatchSyncService.shared.pushSnapshot()
        evaluateBudgets()
        scheduleWeeklySummary()
    }

    private func evaluateBudgets() {
        guard let session else { return }
        var notify = true
        #if DEBUG
        // Ekran görüntüsü kipinde bildirim görüntüye girmesin.
        notify = !ScreenshotSeeder.isRequested
        #endif
        BudgetAlertService.evaluate(session: session, converter: converter(for:), notify: notify)
    }

    private func scheduleWeeklySummary() {
        guard let session, notificationService.isAuthorized else { return }
        WeeklySummaryScheduler.schedule(
            session: session,
            settings: settings,
            converter: converter(for: session.activeProfileCurrency)
        )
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
        settings.profileCurrencyOverride = session?.activeProfileCurrency
        CloudSyncMonitor.shared.session = session
    }

    private func attachWatchSync() {
        WatchSyncService.shared.attach(session: session, settings: settings) { [exchangeRates, settings] currency in
            CurrencyConverter(snapshot: exchangeRates.snapshot, mainCurrency: currency ?? settings.defaultMainCurrency)
        }
    }
}

/// Oturum geri yüklenirken açılış animasyonunun arkasında kalan zemin.
/// (Animasyon kapalıysa — ekran görüntüsü kipi — kısa süre görünür.)
private struct LaunchPlaceholderView: View {
    var body: some View {
        Color("LaunchBackground")
            .ignoresSafeArea()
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

/// Diskteki veriler açılamadığında: boş bir uygulama göstermek yerine verilerin
/// silinmediğini anlatır ve uygulamanın silinmemesini ister.
private struct StoreUnavailableView: View {
    var body: some View {
        ContentUnavailableView {
            Label("Verileriniz şu an açılamadı", systemImage: "externaldrive.badge.exclamationmark")
        } description: {
            Text("Kayıtlarınız silinmedi, cihazınızda ve iCloud'da duruyor. Lütfen uygulamayı silmeyin. Uygulamayı kapatıp yeniden açın; sorun sürerse telefonu yeniden başlatın ya da güncellemeyi bekleyin.")
        }
        .background(Color(.systemGroupedBackground))
    }
}
