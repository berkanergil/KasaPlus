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
    @State private var isBankManagerPresented = false
    @State private var isProfileManagerPresented = false

    var body: some View {
        NavigationStack {
            List {
                profileSection
                TipView(WatchTip())
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                securitySection
                notificationSection
                managementSection
                currencySection
                preferencesSection
                aboutSection
            }
            .readableListWidth()
            .navigationTitle("Ayarlar")
            .sheet(isPresented: $isCategoryManagerPresented) {
                CategoryManagementView()
            }
            .sheet(isPresented: $isBankManagerPresented) {
                BankManagementView()
            }
            .sheet(isPresented: $isProfileManagerPresented) {
                ProfileManagementView()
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
                    systemImage: "faceid",
                    tint: AppTheme.accent
                )
            }
            .disabled(!lockService.isBiometryAvailable)

            if !lockService.isBiometryAvailable {
                Text("Bu cihazda biyometrik doğrulama veya cihaz parolası tanımlı değil.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Güvenlik")
        }
    }

    // MARK: - Bildirimler

    private var notificationSection: some View {
        Section {
            SettingsValueRow(
                title: L10n.text("Durum"),
                systemImage: "bell.badge",
                tint: notifications.isAuthorized ? AppTheme.income : .orange,
                value: notifications.statusDescription
            )

            if notifications.isAuthorized {
                SettingsValueRow(
                    title: L10n.text("Kurulu hatırlatma"),
                    systemImage: "clock.badge.checkmark",
                    tint: AppTheme.accent,
                    value: "\(notifications.scheduledCount)"
                )

                if notifications.skippedPaymentCount > 0 {
                    Text("iOS'un bildirim sınırı nedeniyle en yakın vadeli 20 ödeme hatırlatılıyor; \(notifications.skippedPaymentCount) ödeme sıraya alınmadı.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else if notifications.authorizationStatus == .notDetermined {
                Button {
                    Task {
                        await notifications.requestAuthorizationIfNeeded()
                        session.scheduleReminders()
                    }
                } label: {
                    SettingsRowLabel(title: L10n.text("Bildirimlere izin ver"), systemImage: "bell", tint: AppTheme.accent)
                }
            } else {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        openURL(url)
                    }
                } label: {
                    SettingsRowLabel(title: L10n.text("iOS Ayarları'nı aç"), systemImage: "gear", tint: .orange)
                }
            }
        } header: {
            Text("Bildirimler")
        } footer: {
            Text("Planlı ödemeler vadeden 1 hafta ve 1 gün önce, bir de vade günü hatırlatılır.")
        }
    }

    // MARK: - Yönetim (kategoriler & bankalar)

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

            Button {
                isBankManagerPresented = true
            } label: {
                SettingsDisclosureRow(
                    title: L10n.text("Bankalar"),
                    systemImage: "building.columns",
                    tint: AppTheme.accent,
                    value: "\(session.banks.count)"
                )
            }
        } header: {
            Text("Yönetim")
        }
    }

    // MARK: - Para birimi

    private var currencySection: some View {
        Section {
            // Ayrı sayfa yerine yerinde açılan menü.
            Picker(selection: Binding(
                get: { settings.mainCurrency },
                set: { settings.mainCurrency = $0 }
            )) {
                ForEach(Currency.allCases) { currency in
                    Text(currency.title).tag(currency)
                }
            } label: {
                SettingsRowLabel(
                    title: L10n.text("Ana para birimi"),
                    systemImage: "chart.bar.doc.horizontal",
                    tint: AppTheme.accent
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
                    tint: AppTheme.accent
                )
            }
            .pickerStyle(.menu)

            Button {
                Task { await exchangeRates.refresh() }
            } label: {
                HStack {
                    SettingsRowLabel(
                        title: L10n.text("Kurları güncelle"),
                        systemImage: "arrow.clockwise",
                        tint: AppTheme.accent
                    )
                    if exchangeRates.isRefreshing {
                        Spacer()
                        ProgressView().controlSize(.small)
                    }
                }
            }
            .disabled(exchangeRates.isRefreshing)
        } header: {
            Text("Para Birimi")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text(exchangeRates.statusDescription)
                if let error = exchangeRates.lastErrorMessage {
                    Text(error).foregroundStyle(.orange)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Görünüm & dil

    private var preferencesSection: some View {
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
                    tint: AppTheme.accent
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
                    tint: AppTheme.accent
                )
            }
            .pickerStyle(.menu)
        } header: {
            Text("Görünüm")
        }
    }

    // MARK: - Hakkında

    private var aboutSection: some View {
        Section {
            SettingsValueRow(
                title: L10n.text("Sürüm"),
                systemImage: "info.circle",
                tint: .secondary,
                value: Self.versionString
            )
            SettingsValueRow(
                title: L10n.text("Bulut Yedekleme"),
                systemImage: "icloud",
                tint: AppTheme.income,
                value: L10n.text("Etkin")
            )
        } header: {
            Text("Hakkında")
        }
    }

    private static var versionString: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(version) (\(build))"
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
