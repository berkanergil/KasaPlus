import SwiftUI
import TipKit
import UIKit

struct SettingsView: View {

    @Environment(AppSession.self) private var session
    @Environment(AppSettings.self) private var settings
    @Environment(BiometricLockService.self) private var lockService
    @Environment(ExchangeRateService.self) private var exchangeRates
    @Environment(NotificationService.self) private var notifications
    @Environment(\.openURL) private var openURL

    @State private var isCategoryManagerPresented = false
    @State private var isProfileManagerPresented = false
    @State private var isBudgetManagerPresented = false
    @State private var updateCheck: UpdateCheckState = .idle

    private enum UpdateCheckState: Equatable { case idle, checking, upToDate, failed }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ScreenHeader(title: "Ayarlar")
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())

                profileSection
                CloudSyncSection()
                TipView(WatchTip())
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                managementSection
                notificationsSection
                securitySection
                appearanceSection
                currencySection
                aboutSection
            }
            // Diğer sayfalarla uyum için satırlar varsayılandan 1 punto küçük.
            .font(.system(size: 16))
            .readableListWidth()
            .navigationTitle("Ayarlar")
            // Başlık ve düğmeler içerikteki tek satırda (bkz. ScreenHeader).
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $isCategoryManagerPresented) {
                CategoryManagementView()
            }
            .sheet(isPresented: $isProfileManagerPresented) {
                ProfileManagementView()
            }
            .sheet(isPresented: $isBudgetManagerPresented) {
                BudgetManagementView()
            }
            .task { await notifications.refreshAuthorizationStatus() }
        }
    }

    // MARK: - Profil

    private var profileSection: some View {
        Section {
            NavigationLink {
                ProfileView()
            } label: {
                ProfileHeader(size: 46)
            }
        }
    }

    // MARK: - Yönetim (profiller, bütçeler, kategoriler)

    private var managementSection: some View {
        Section {
            Button {
                isProfileManagerPresented = true
            } label: {
                SettingsDisclosureRow(
                    title: L10n.text("Profiller"),
                    systemImage: "person.2",
                    tint: .orange,
                    value: "\(session.profiles.count)"
                )
            }
            .tint(.primary)

            Button {
                isBudgetManagerPresented = true
            } label: {
                SettingsDisclosureRow(
                    title: L10n.text("Bütçeler"),
                    systemImage: "gauge.with.dots.needle.33percent",
                    tint: AppTheme.expense,
                    value: budgetCountText
                )
            }
            .tint(.primary)

            Button {
                isCategoryManagerPresented = true
            } label: {
                SettingsDisclosureRow(
                    title: L10n.text("Kategoriler"),
                    systemImage: "square.grid.2x2",
                    tint: AppTheme.income,
                    value: "\(session.categories.count)"
                )
            }
            .tint(.primary)
        } header: {
            Text("Yönetim")
        }
    }

    /// Bütçeler `dataVersion` değiştikçe yeniden sayılır.
    private var budgetCountText: String {
        _ = session.dataVersion
        return "\(session.fetchBudgets().count)"
    }

    // MARK: - Bildirimler

    private var notificationsSection: some View {
        Section {
            reminderRow

            Toggle(isOn: Binding(
                get: { settings.weeklySummaryEnabled },
                set: { settings.weeklySummaryEnabled = $0 }
            )) {
                SettingsRowLabel(
                    title: L10n.text("Haftalık özet"),
                    systemImage: "calendar.badge.clock",
                    tint: .orange
                )
            }
            .disabled(!notifications.isAuthorized)
        } header: {
            Text("Bildirimler")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("Haftalık özet, her pazar 20:00'de bu haftaki harcamanızı geçen haftayla karşılaştırır.")
                if notifications.isAuthorized, notifications.skippedPaymentCount > 0 {
                    Text("iOS'un bildirim sınırı nedeniyle en yakın hatırlatmalar kuruldu; \(notifications.skippedPaymentCount) ödemenin hatırlatması uygulamayı açtığınızda kurulacak.")
                        .foregroundStyle(.orange)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Güvenlik

    private var securitySection: some View {
        Section {
            Toggle(isOn: Binding(
                get: { lockService.isEnabled },
                set: { newValue in
                    Task { await lockService.setEnabled(newValue) }
                }
            )) {
                SettingsRowLabel(
                    title: L10n.format("%@ ile kilitle", lockService.biometryDescription),
                    systemImage: lockIcon,
                    tint: .indigo
                )
            }
            .disabled(!lockService.isBiometryAvailable)
        } header: {
            Text("Güvenlik")
        } footer: {
            if lockService.isBiometryAvailable {
                Text("Açıkken Kasa+ her açılışta ve 15 saniyeden uzun arka planda kaldıktan sonra kilidi açmanızı ister.")
            } else {
                Text("Bu cihazda biyometrik doğrulama veya cihaz parolası tanımlı değil.")
            }
        }
    }

    private var lockIcon: String {
        switch lockService.biometryDescription {
        case "Face ID": return "faceid"
        case "Touch ID": return "touchid"
        case "Optic ID": return "opticid"
        default: return "lock.fill"
        }
    }

    // MARK: - Görünüm

    private var appearanceSection: some View {
        Section {
            Picker(selection: Binding(
                get: { settings.appearance },
                set: { settings.appearance = $0 }
            )) {
                ForEach(AppearanceMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            } label: {
                SettingsRowLabel(
                    title: L10n.text("Tema"),
                    systemImage: "circle.lefthalf.filled",
                    tint: .purple
                )
            }
            .pickerStyle(.menu)

            Picker(selection: Binding(
                get: { settings.language },
                set: { settings.language = $0 }
            )) {
                ForEach(AppLanguage.allCases) { language in
                    Text(language.title).tag(language)
                }
            } label: {
                SettingsRowLabel(
                    title: L10n.text("Uygulama dili"),
                    systemImage: "globe",
                    tint: .blue
                )
            }
            .pickerStyle(.menu)

            Toggle(isOn: Binding(
                get: { settings.launchSoundEnabled },
                set: { settings.launchSoundEnabled = $0 }
            )) {
                SettingsRowLabel(
                    title: L10n.text("Açılış sesi"),
                    systemImage: "speaker.wave.2.fill",
                    tint: .pink
                )
            }
        } header: {
            Text("Görünüm ve Ses")
        }
    }

    /// Bildirim durumu ve kurulu hatırlatma sayısı tek satırda; izin yoksa satır
    /// izni ister ya da iOS Ayarları'nı açar.
    @ViewBuilder
    private var reminderRow: some View {
        if notifications.isAuthorized {
            // Ses, kilit ekranı vb. iOS'ta ayarlanır.
            Button {
                if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                    openURL(url)
                }
            } label: {
                SettingsDisclosureRow(
                    title: L10n.text("Hatırlatmalar"),
                    systemImage: "bell.badge.fill",
                    tint: .red,
                    value: notifications.scheduledCount > 0
                        ? L10n.format("Açık · %lld", notifications.scheduledCount)
                        : L10n.text("Açık")
                )
            }
            .tint(.primary)
        } else if notifications.authorizationStatus == .notDetermined {
            Button {
                Task {
                    await notifications.requestAuthorizationIfNeeded()
                    session.scheduleReminders()
                }
            } label: {
                SettingsDisclosureRow(
                    title: L10n.text("Hatırlatmalar"),
                    systemImage: "bell",
                    tint: .orange,
                    value: L10n.text("İzin ver")
                )
            }
            .tint(.primary)
        } else {
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    openURL(url)
                }
            } label: {
                SettingsDisclosureRow(
                    title: L10n.text("Hatırlatmalar"),
                    systemImage: "bell.slash",
                    tint: .orange,
                    value: L10n.text("Kapalı")
                )
            }
            .tint(.primary)
        }
    }

    // MARK: - Para birimi

    private var currencySection: some View {
        Section {
            // Ayrı sayfa yerine yerinde açılan menü.
            Picker(selection: Binding(
                get: { settings.defaultMainCurrency },
                set: { settings.defaultMainCurrency = $0 }
            )) {
                ForEach(Currency.allCases) { currency in
                    Text(currency.title).tag(currency)
                }
            } label: {
                SettingsRowLabel(
                    title: L10n.text("Ana para birimi"),
                    systemImage: "chart.bar.doc.horizontal",
                    tint: AppTheme.income
                )
            }
            .pickerStyle(.menu)

            Picker(selection: Binding(
                get: { settings.defaultEntryCurrency },
                set: { settings.defaultEntryCurrency = $0 }
            )) {
                ForEach(Currency.allCases) { currency in
                    Text(currency.title).tag(currency)
                }
            } label: {
                SettingsRowLabel(
                    title: L10n.text("Yeni kayıt birimi"),
                    systemImage: "plus.square",
                    tint: .teal
                )
            }
            .pickerStyle(.menu)

            // Kurlar kendiliğinden güncellenir; tek satırda son güncelleme ve yenile düğmesi.
            HStack(spacing: 8) {
                SettingsRowLabel(
                    title: L10n.text("Döviz kurları"),
                    systemImage: "arrow.left.arrow.right",
                    tint: .cyan
                )
                Spacer(minLength: 8)
                Text(ratesStatus)
                    .font(.subheadline)
                    .foregroundStyle(exchangeRates.lastErrorMessage == nil ? Color.secondary : Color.orange)
                    .lineLimit(1)
                if exchangeRates.isRefreshing {
                    ProgressView().controlSize(.small)
                } else {
                    Button {
                        Task { await exchangeRates.refresh() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Kurları güncelle")
                }
            }
        } header: {
            Text("Para Birimi")
        } footer: {
            Text("Toplamlar ve raporlar ana para biriminde gösterilir; profile ayrı bir birim atadıysanız o profilde onunki geçerlidir. Yeni kayıtlar yeni kayıt birimiyle açılır.")
        }
    }

    // MARK: - Hakkında

    private var aboutSection: some View {
        Section {
            HStack(spacing: 8) {
                SettingsRowLabel(
                    title: L10n.text("Sürüm"),
                    systemImage: "info.circle.fill",
                    tint: .gray
                )
                Spacer(minLength: 8)
                Text("\(AppUpdateChecker.shared.currentVersion) (\(AppUpdateChecker.shared.buildNumber))")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .accessibilityElement(children: .combine)

            Button {
                updateCheck = .checking
                Task {
                    switch await AppUpdateChecker.shared.checkNow() {
                    case .upToDate: updateCheck = .upToDate
                    case .updateAvailable: updateCheck = .idle
                    case .failed: updateCheck = .failed
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    SettingsRowLabel(
                        title: L10n.text("Güncellemeleri denetle"),
                        systemImage: "arrow.down.app.fill",
                        tint: AppTheme.accent
                    )
                    Spacer(minLength: 8)
                    updateCheckStatus
                }
            }
            .tint(.primary)
            .disabled(updateCheck == .checking)

            Button {
                Task { await AppUpdateChecker.shared.openReviewPage() }
            } label: {
                SettingsDisclosureRow(
                    title: L10n.text("Kasa+'ı değerlendir"),
                    systemImage: "star.fill",
                    tint: .yellow,
                    value: ""
                )
            }
            .tint(.primary)
        } header: {
            Text("Hakkında")
        }
    }

    @ViewBuilder
    private var updateCheckStatus: some View {
        switch updateCheck {
        case .idle:
            EmptyView()
        case .checking:
            ProgressView().controlSize(.small)
        case .upToDate:
            Label("Güncel", systemImage: "checkmark.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(AppTheme.income)
        case .failed:
            Text("Denetlenemedi")
                .font(.subheadline)
                .foregroundStyle(.orange)
        }
    }

    /// "Bugün 09:40", "13 Eki" ya da hata durumunda "Güncellenemedi".
    private var ratesStatus: String {
        if exchangeRates.lastErrorMessage != nil { return L10n.text("Güncellenemedi") }
        let snapshot = exchangeRates.snapshot
        if snapshot.isPlaceholder { return L10n.text("Henüz güncellenmedi") }
        if Calendar.turkish.isDateInToday(snapshot.fetchedAt) {
            return L10n.format("Bugün %@", snapshot.fetchedAt.formatted(.dateTime.hour().minute().locale(Formatters.locale)))
        }
        return Formatters.shortDay.string(from: snapshot.fetchedAt)
    }
}

// MARK: - Profil sayfası

/// Hesap bilgileri ve hesap işlemleri (oturumu kapat, hesabı sil).
/// Ayarlar ana ekranını sade tutmak için profil satırının arkasında yer alır.
private struct ProfileView: View {

    @Environment(AppleAuthService.self) private var authService

    @State private var isSignOutConfirmationPresented = false
    @State private var isDeleteAccountPresented = false

    var body: some View {
        List {
            Section {
                ProfileHeader(size: 60)
                    .padding(.vertical, 6)
            }

            Section {
                Button("Oturumu kapat", role: .destructive) {
                    isSignOutConfirmationPresented = true
                }
            }

            // App Store Review Guideline 5.1.1(v): hesap oluşturmayı destekleyen
            // uygulamalar hesabın uygulama içinden silinmesine de izin vermelidir.
            Section {
                Button("Hesabı sil", role: .destructive) {
                    isDeleteAccountPresented = true
                }
            } footer: {
                Text("\"Hesabı sil\" hesabınızı ve tüm verilerinizi kalıcı olarak kaldırır; bu işlem geri alınamaz.")
            }
        }
        .readableListWidth()
        .navigationTitle("Profil")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $isDeleteAccountPresented) {
            DeleteAccountView()
        }
        .confirmationDialog(
            "Oturumu kapat",
            isPresented: $isSignOutConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button("Oturumu kapat", role: .destructive) {
                authService.signOut()
            }
            Button("Vazgeç", role: .cancel) {}
        } message: {
            Text("Verileriniz cihazınızda kalır. Tekrar giriş yaptığınızda kaldığınız yerden devam edersiniz.")
        }
    }
}

/// Avatar + ad + e-posta satırı; ayarlar listesinde ve profil sayfasında kullanılır.
private struct ProfileHeader: View {

    @Environment(AppSession.self) private var session
    let size: CGFloat

    var body: some View {
        HStack(spacing: 14) {
            ProfileAvatar(name: session.user.displayName, size: size)
            VStack(alignment: .leading, spacing: 2) {
                Text(session.user.displayName ?? L10n.text("Kasa+ Kullanıcısı"))
                    .font(.headline)
                    .lineLimit(1)
                Text(session.user.email?.isEmpty == false
                     ? (session.user.email ?? "")
                     : L10n.text("Apple ID ile giriş yapıldı"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Taşmaya dayanıklı satır bileşenleri

/// İkon + başlık. Başlık tek satırda kalır, sığmazsa küçültülür —
/// böylece değer alanıyla çakışıp alt satıra taşmaz.
struct SettingsRowLabel: View {
    let title: String
    let systemImage: String
    var tint: Color = .accentColor

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.footnote)
                .foregroundStyle(tint)
                .frame(width: 26, height: 26)
                .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))

            Text(title)
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .layoutPriority(1)
        }
    }
}

/// Sol tarafta ikon + başlık, sağda değer. Değer uzunsa kısaltılır.
struct SettingsValueRow: View {
    let title: String
    let systemImage: String
    var tint: Color = .accentColor
    let value: String

    var body: some View {
        HStack(spacing: 8) {
            SettingsRowLabel(title: title, systemImage: systemImage, tint: tint)
            Spacer(minLength: 8)
            Text(value)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: 170, alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title): \(value)")
    }
}

/// Alt ekrana giden satır (değer + chevron).
struct SettingsDisclosureRow: View {
    let title: String
    let systemImage: String
    var tint: Color = .accentColor
    let value: String

    var body: some View {
        HStack(spacing: 8) {
            SettingsRowLabel(title: title, systemImage: systemImage, tint: tint)
            Spacer(minLength: 8)
            Text(value)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
    }
}

// MARK: - iCloud yedeği

/// iCloud yedeğinin cihazdaki verilerle eşit olup olmadığı; eşit değilse "Eşitle".
private struct CloudSyncSection: View {

    @Environment(AppSession.self) private var session

    private var monitor: CloudSyncMonitor { .shared }

    var body: some View {
        Section {
            // Durum ve açıklama tek satırda: ayrı satır olunca araya çizgi giriyordu.
            VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                SettingsRowLabel(title: L10n.text("iCloud yedeği"), systemImage: "icloud.fill", tint: AppTheme.accent)
                Spacer(minLength: 8)
                statusLabel
                if monitor.canRequestSync {
                    Button("Eşitle") {
                        monitor.requestSync(session: session)
                    }
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            if let detail {
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 36)
            }
            }
        }
        .onAppear { monitor.refreshAccountStatus() }
    }

    @ViewBuilder
    private var statusLabel: some View {
        switch monitor.status {
        case .checking:
            Text("Kontrol ediliyor").foregroundStyle(.secondary).font(.subheadline)
        case .syncing:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Eşitleniyor").foregroundStyle(.secondary)
            }
            .font(.subheadline)
        case .synced:
            Label("Eşit", systemImage: "checkmark.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(AppTheme.income)
        case .pending:
            Label("Eşitlenmedi", systemImage: "exclamationmark.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.orange)
        case .failed:
            Label("Eşitlenmedi", systemImage: "exclamationmark.icloud.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.orange)
        case .noAccount, .disabled:
            Label("Kapalı", systemImage: "xmark.icloud.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.orange)
        }
    }

    /// Satırın altındaki kısa açıklama; yalnızca gerektiğinde.
    private var detail: String? {
        switch monitor.status {
        case .synced(let date):
            return L10n.format("Son eşitleme: %@", Formatters.dateTime.string(from: date))
        case .pending:
            return L10n.text("Bu cihazdaki son değişiklikler henüz iCloud'a gönderilmedi.")
        case .noAccount:
            return L10n.text("iCloud'a giriş yapın ve Ayarlar ▸ iCloud'da Kasa+'ı açın. Kayıtlarınız bu cihazda durur.")
        case .disabled:
            return L10n.text("Bu oturumda iCloud eşitlemesi açılamadı. Uygulamayı kapatıp yeniden açın.")
        case .failed(let message):
            return message
        case .checking, .syncing:
            return nil
        }
    }
}
