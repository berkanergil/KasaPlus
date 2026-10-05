import SwiftUI
import SwiftData

/// Hesap silme akışı (App Store Review Guideline 5.1.1(v)).
///
/// Üç aşama: ne silineceğinin özeti → geri alınamaz uyarısı ve onay → sonuç.
/// Onaydan sonra işlem geri alınamaz; kullanıcı giriş ekranına döner.
struct DeleteAccountView: View {

    @Environment(AppSession.self) private var session
    @Environment(AppSettings.self) private var settings
    @Environment(AppleAuthService.self) private var authService
    @Environment(BiometricLockService.self) private var lockService
    @Environment(NotificationService.self) private var notifications
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var summary = AccountDeletionService.Summary()
    @State private var isConfirmationPresented = false
    @State private var isDeleting = false
    @State private var isDeleted = false
    @State private var isFinishing = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Group {
                if isDeleted {
                    deletedState
                } else {
                    confirmationForm
                }
            }
            .navigationTitle("Hesabı sil")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !isDeleted {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Vazgeç") { dismiss() }
                            .disabled(isDeleting)
                    }
                }
            }
            .interactiveDismissDisabled(isDeleting || isDeleted)
            .task { summary = AccountDeletionService.summary(userID: session.user.id, context: modelContext) }
            .alert("Hesabınız kalıcı olarak silinsin mi?", isPresented: $isConfirmationPresented) {
                Button("Hesabımı sil", role: .destructive) { performDeletion() }
                Button("Vazgeç", role: .cancel) {}
            } message: {
                Text("Bu işlem geri alınamaz. Tüm kayıtlarınız bu cihazdan ve iCloud yedeğinizden silinir.")
            }
        }
    }

    // MARK: - Onay ekranı

    private var confirmationForm: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.title2)
                        .foregroundStyle(AppTheme.expense)
                    Text("Hesabınızı sildiğinizde, Kasa+ içindeki tüm verileriniz kalıcı olarak silinir. Bu işlem geri alınamaz.")
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 6)
            }

            Section {
                DeletionSummaryRow(
                    title: L10n.text("İşlemler"),
                    systemImage: "list.bullet.rectangle",
                    count: summary.transactions
                )
                DeletionSummaryRow(
                    title: L10n.text("Planlı Ödemeler"),
                    systemImage: "calendar.badge.clock",
                    count: summary.plannedPayments
                )
                DeletionSummaryRow(
                    title: L10n.text("Kategoriler"),
                    systemImage: "square.grid.2x2",
                    count: summary.categories
                )
                DeletionSummaryRow(
                    title: L10n.text("Bankalar"),
                    systemImage: "building.columns",
                    count: summary.banks
                )
                DeletionSummaryRow(
                    title: L10n.text("Profiller"),
                    systemImage: "person.2",
                    count: summary.profiles
                )
            } header: {
                Text("Silinecek veriler")
            } footer: {
                Text("Bunlara ek olarak hesap bilgileriniz, uygulama tercihleriniz ve kurulu ödeme hatırlatmaları silinir. Kayıtlarınız iCloud ile eşitlendiği için diğer cihazlarınızdan da kaldırılır.")
            }

            Section {
                Button(role: .destructive) {
                    isConfirmationPresented = true
                } label: {
                    HStack {
                        Text("Hesabımı kalıcı olarak sil")
                        if isDeleting {
                            Spacer()
                            ProgressView().controlSize(.small)
                        }
                    }
                }
                .disabled(isDeleting)
            } footer: {
                if let errorMessage {
                    Text(errorMessage)
                        .foregroundStyle(AppTheme.expense)
                } else {
                    Text("Hesabınızı silmek yerine yalnızca çıkış yapmak isterseniz Ayarlar ▸ Profil bölümündeki \"Oturumu kapat\" seçeneğini kullanabilirsiniz; verileriniz korunur.")
                }
            }
        }
    }

    // MARK: - Silindi ekranı

    private var deletedState: some View {
        VStack(spacing: 18) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 56))
                .foregroundStyle(AppTheme.income)

            VStack(spacing: 8) {
                Text("Hesabınız silindi")
                    .font(.title3.bold())
                Text("Tüm verileriniz kalıcı olarak silindi. Dilediğiniz zaman Apple ile yeniden giriş yaparak baştan başlayabilirsiniz.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text("Dilerseniz iOS Ayarlar ▸ Apple Kimliği ▸ Şifre ve Güvenlik ▸ \"Apple ile Oturum Aç\" listesinden Kasa+'ın erişimini de kaldırabilirsiniz.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Spacer()

            Button {
                finishAndSignOut()
            } label: {
                Text("Tamam")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))
        // Ekran başka bir yolla kapanırsa da oturum mutlaka kapatılsın.
        .onDisappear { finishAndSignOut() }
    }

    // MARK: - Aksiyonlar

    private func performDeletion() {
        guard !isDeleting else { return }
        isDeleting = true
        errorMessage = nil
        do {
            try AccountDeletionService.deleteUserData(
                userID: session.user.id,
                context: modelContext,
                notificationService: notifications,
                lockService: lockService,
                settings: settings
            )
            session.handleAccountDeleted()
            isDeleting = false
            isDeleted = true
        } catch {
            isDeleting = false
            errorMessage = error.localizedDescription
        }
    }

    /// Silme onayı kapatılırken çağrılır. Önce sayfa kapatılır, ardından oturum
    /// sonlandırılır: sıra ters olsaydı bu sayfayı taşıyan ekran (ve oturuma bağlı
    /// ortam nesneleri) kullanıcı onayı görmeden anında kaldırılırdı.
    private func finishAndSignOut() {
        guard isDeleted, !isFinishing else { return }
        isFinishing = true
        dismiss()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            AccountDeletionService.finalizeSignOut(authService: authService)
        }
    }
}

/// "Silinecek veriler" listesindeki tek satır.
private struct DeletionSummaryRow: View {
    let title: String
    let systemImage: String
    let count: Int

    var body: some View {
        HStack(spacing: 8) {
            SettingsRowLabel(title: title, systemImage: systemImage, tint: AppTheme.expense)
            Spacer(minLength: 8)
            Text("\(count)")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title): \(count)")
    }
}
