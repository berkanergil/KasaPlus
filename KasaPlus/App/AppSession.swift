import Foundation
import SwiftData
import Observation
import AppIntents
import UIKit
import TipKit

/// Oturum açmış kullanıcıya bağlı bağımlılık kabı (composition root).
///
/// Tüm ViewModel'ler veri erişimini bu nesnedeki repository protokolleri üzerinden yapar.
/// `dataVersion` her yazma sonrası artar; ekranlar bunu izleyerek kendilerini tazeler —
/// böylece SwiftData'ya doğrudan bağlı olmadan reaktif kalırlar.
@MainActor
@Observable
final class AppSession {

    let user: AuthenticatedUser

    @ObservationIgnored let transactionRepository: TransactionRepositoryProtocol
    @ObservationIgnored let categoryRepository: CategoryRepositoryProtocol
    @ObservationIgnored let bankRepository: BankRepositoryProtocol
    @ObservationIgnored let plannedPaymentRepository: PlannedPaymentRepositoryProtocol
    @ObservationIgnored let profileRepository: ProfileRepositoryProtocol
    @ObservationIgnored let notificationService: NotificationService
    @ObservationIgnored private let modelContext: ModelContext

    /// Kategoriler ve bankalar az sayıda olduğu için bellekte tutulur.
    private(set) var categories: [Category] = []
    private(set) var banks: [Bank] = []
    /// Kullanıcının profilleri (en az bir tane) ve seçili olanın kapsamı.
    private(set) var profiles: [Profile] = []
    private(set) var activeScope: ProfileScope?
    /// Herhangi bir yazma işleminden sonra artar.
    private(set) var dataVersion: Int = 0
    private(set) var lastErrorMessage: String?

    init(
        user: AuthenticatedUser,
        modelContext: ModelContext,
        notificationService: NotificationService
    ) {
        self.user = user
        self.notificationService = notificationService
        self.modelContext = modelContext

        // Profil desteğine geçiş: eski kayıtlar "Kişisel" profile atanır.
        ProfileMigrator.migrateIfNeeded(userID: user.id, context: modelContext)

        let transactionRepository = SwiftDataTransactionRepository(context: modelContext, userID: user.id)
        let categoryRepository = SwiftDataCategoryRepository(context: modelContext, userID: user.id)
        let bankRepository = SwiftDataBankRepository(context: modelContext, userID: user.id)
        let plannedPaymentRepository = SwiftDataPlannedPaymentRepository(context: modelContext, userID: user.id)
        let profileRepository = SwiftDataProfileRepository(context: modelContext, userID: user.id)

        self.transactionRepository = transactionRepository
        self.categoryRepository = categoryRepository
        self.bankRepository = bankRepository
        self.plannedPaymentRepository = plannedPaymentRepository
        self.profileRepository = profileRepository

        reloadProfiles()
        try? categoryRepository.seedDefaultsIfNeeded()
        try? bankRepository.seedDefaultsIfNeeded()
        reloadLookups()

        // Güncelleyen kullanıcıların zaten kaydı var; "ilk kaydını ekle" ipucu gösterilmez.
        if (try? transactionRepository.earliestTransactionDate()) != nil {
            FirstEntryTip.hasAddedEntry = true
        }

        // Bildirimden gelen "Ödedim" aksiyonu veriyi değiştirdiğinde ekranlar tazelensin.
        NotificationRouter.shared.onDataChanged = { [weak self] in
            self?.dataVersion &+= 1
            self?.scheduleReminders()
        }
    }

    // MARK: - Profiller

    var activeProfileID: UUID? { activeScope?.profileID }

    var activeProfile: Profile? {
        profiles.first { $0.id == activeScope?.profileID }
    }

    /// Birden çok profil varken kayıtların yanında profil adı gösterilir.
    var hasMultipleProfiles: Bool { profiles.count > 1 }

    /// Profil adı; tek profil varken ayırt etmeye gerek olmadığı için `nil`.
    func profileLabel(id: UUID?) -> String? {
        guard hasMultipleProfiles else { return nil }
        return profiles.first { $0.id == (id ?? profiles.first?.id) }?.name
    }

    /// Verilen profilin depo kapsamı (profili atanmamış kayıtlar ilk profile sayılır).
    func scope(for profileID: UUID) -> ProfileScope {
        ProfileScope(profileID: profileID, includesUnassigned: profiles.first?.id == profileID)
    }

    private func reloadProfiles() {
        profiles = (try? profileRepository.fetchAll()) ?? []
        activeScope = ActiveProfilePreference.resolve(userID: user.id, profiles: profiles)
        transactionRepository.scope = activeScope
        plannedPaymentRepository.scope = activeScope
    }

    /// Etkin profili değiştirir; seçim cihazda kalıcıdır.
    func selectProfile(id: UUID) {
        guard id != activeScope?.profileID, profiles.contains(where: { $0.id == id }) else { return }
        ActiveProfilePreference.save(id, userID: user.id)
        reloadProfiles()
        ProfileTip().invalidate(reason: .actionPerformed)
        dataVersion &+= 1
    }

    @discardableResult
    func saveProfile(_ draft: ProfileDraft) -> Bool {
        let result = perform { try profileRepository.save(draft) }
        reloadProfiles()
        if result, draft.id == nil {
            ProfileTip().invalidate(reason: .actionPerformed)
        }
        KasaPlusShortcuts.updateAppShortcutParameters()
        scheduleReminders()
        return result
    }

    @discardableResult
    func deleteProfile(id: UUID, policy: ProfileDeletionPolicy) -> Bool {
        if case .moveRecords(let target) = policy, activeScope?.profileID == id {
            ActiveProfilePreference.save(target, userID: user.id)
        }
        let result = perform { try profileRepository.delete(id: id, policy: policy) }
        reloadProfiles()
        KasaPlusShortcuts.updateAppShortcutParameters()
        scheduleReminders()
        return result
    }

    func profileRecordCount(id: UUID) -> Int {
        (try? profileRepository.recordCount(profileID: id)) ?? 0
    }

    /// Uygulama öne geldiğinde: iCloud'dan eski sürüm cihazlarından gelen, profili
    /// olmayan kayıtlar ve başka cihazda eklenen profiller için.
    func refreshProfilesAfterSync() {
        let migrated = ProfileMigrator.migrateIfNeeded(userID: user.id, context: modelContext)
        let previous = profiles.map { "\($0.id)|\($0.name)" }
        reloadProfiles()
        if migrated || previous != profiles.map({ "\($0.id)|\($0.name)" }) {
            dataVersion &+= 1
        }
    }

    // MARK: - Sözlükler (kategori & banka)

    func reloadLookups() {
        categories = (try? categoryRepository.fetchAll()) ?? []
        banks = (try? bankRepository.fetchAll()) ?? []
        // Siri'nin "market gideri ekle" gibi ifadelerde tanıdığı kategori listesi.
        // Güncelleme eylem nesneleri oluşturur; arka planda (Watch uyandırması) yapılırsa
        // Watch bağlantısı gereksiz yere ertelenir, bu yüzden yalnızca ön planda yapılır.
        if UIApplication.shared.applicationState != .background {
            KasaPlusShortcuts.updateAppShortcutParameters()
        }
    }

    func categories(for type: TransactionType) -> [Category] {
        categories.filter { $0.type == type }
    }

    func category(id: UUID?) -> Category? {
        guard let id else { return nil }
        return categories.first { $0.id == id }
    }

    func categoryName(id: UUID?) -> String {
        category(id: id)?.name ?? L10n.text("Silinmiş kategori")
    }

    func bank(id: UUID?) -> Bank? {
        guard let id else { return nil }
        return banks.first { $0.id == id }
    }

    func bankName(id: UUID?) -> String? {
        guard let id else { return nil }
        return banks.first { $0.id == id }?.name ?? L10n.text("Silinmiş banka")
    }

    // MARK: - İşlemler

    @discardableResult
    func saveTransaction(_ draft: TransactionDraft) -> Bool {
        let saved = perform { try transactionRepository.save(draft) }
        if saved, draft.id == nil {
            KasaTips.transactionAdded()
        }
        return saved
    }

    /// Çoklu girişte tüm satırları tek seferde kaydeder.
    @discardableResult
    func saveTransactions(_ drafts: [TransactionDraft]) -> Bool {
        let saved = perform { try transactionRepository.saveAll(drafts) }
        if saved {
            for draft in drafts where draft.id == nil {
                KasaTips.transactionAdded()
            }
        }
        return saved
    }

    @discardableResult
    func deleteTransaction(id: UUID) -> Bool {
        perform { try transactionRepository.delete(id: id) }
    }

    func fetchTransactions(_ filter: TransactionFilter) -> [FinanceTransaction] {
        (try? transactionRepository.fetch(filter)) ?? []
    }

    func fetchTransactions(_ filter: TransactionFilter, in scope: ProfileScope) -> [FinanceTransaction] {
        (try? transactionRepository.fetch(filter, in: scope)) ?? []
    }

    // MARK: - Kategoriler

    @discardableResult
    func saveCategory(_ draft: CategoryDraft) -> Bool {
        let result = perform { try categoryRepository.save(draft) }
        reloadLookups()
        return result
    }

    @discardableResult
    func deleteCategory(id: UUID) -> Bool {
        let result = perform { try categoryRepository.delete(id: id) }
        reloadLookups()
        return result
    }

    @discardableResult
    func reorderCategories(ids: [UUID]) -> Bool {
        let result = perform { try categoryRepository.reorder(ids: ids) }
        reloadLookups()
        return result
    }

    func transactionCount(categoryID: UUID) -> Int {
        (try? categoryRepository.transactionCount(categoryID: categoryID)) ?? 0
    }

    // MARK: - Bankalar

    @discardableResult
    func saveBank(_ draft: BankDraft) -> Bool {
        let result = perform { try bankRepository.save(draft) }
        reloadLookups()
        return result
    }

    @discardableResult
    func deleteBank(id: UUID) -> Bool {
        let result = perform { try bankRepository.delete(id: id) }
        reloadLookups()
        return result
    }

    @discardableResult
    func reorderBanks(ids: [UUID]) -> Bool {
        let result = perform { try bankRepository.reorder(ids: ids) }
        reloadLookups()
        return result
    }

    func transactionCount(bankID: UUID) -> Int {
        (try? bankRepository.transactionCount(bankID: bankID)) ?? 0
    }

    // MARK: - Planlanan ödemeler

    func fetchPlannedPayments() -> [PlannedPayment] {
        (try? plannedPaymentRepository.fetchAll()) ?? []
    }

    func plannedPayment(id: UUID) -> PlannedPayment? {
        try? plannedPaymentRepository.payment(id: id)
    }

    /// Önümüzdeki `days` gün içinde vadesi gelen (veya gecikmiş) bekleyen ödemeler.
    func upcomingPlannedPayments(within days: Int = 7) -> [PlannedPayment] {
        upcomingPlannedPayments(within: days, in: activeScope)
    }

    func upcomingPlannedPayments(within days: Int, in scope: ProfileScope?) -> [PlannedPayment] {
        let pending = (try? plannedPaymentRepository.fetchPending(in: scope)) ?? []
        return pending.filter { $0.daysRemaining() <= days }
    }

    @discardableResult
    func savePlannedPayment(_ draft: PlannedPaymentDraft) -> Bool {
        let result = perform { try plannedPaymentRepository.save(draft) }
        scheduleReminders()
        return result
    }

    @discardableResult
    func deletePlannedPayment(id: UUID) -> Bool {
        let result = perform { try plannedPaymentRepository.delete(id: id) }
        notificationService.cancel(paymentID: id)
        scheduleReminders()
        return result
    }

    @discardableResult
    func postponePlannedPayment(id: UUID, to newDate: Date) -> Bool {
        let result = perform { try plannedPaymentRepository.postpone(id: id, to: newDate) }
        scheduleReminders()
        return result
    }

    /// Planlanan ödemeyi gerçek gidere dönüştürür.
    @discardableResult
    func markPlannedPaymentPaid(id: UUID, on date: Date = .now) -> Bool {
        let result = perform { try plannedPaymentRepository.markPaid(id: id, on: date) }
        notificationService.cancel(paymentID: id)
        scheduleReminders()
        return result
    }

    @discardableResult
    func markPlannedPaymentPending(id: UUID) -> Bool {
        let result = perform { try plannedPaymentRepository.markPending(id: id) }
        scheduleReminders()
        return result
    }

    /// Tüm profillerin bekleyen ödemeleri için bildirimleri baştan kurar.
    func scheduleReminders() {
        let payments = (try? plannedPaymentRepository.fetchPending(in: nil)) ?? []
        let lookup: (UUID) -> String? = { [weak self] id in self?.category(id: id)?.name }
        let profileLookup: (UUID?) -> String? = { [weak self] id in self?.profileLabel(id: id) }
        let fallbackProfileID = profiles.first?.id
        Task {
            await notificationService.reschedule(
                payments: payments,
                categoryName: lookup,
                profileName: profileLookup,
                fallbackProfileID: fallbackProfileID
            )
        }
    }

    // MARK: - Hesap silme

    /// Hesap silindikten sonra bellekteki önbelleği boşaltır.
    /// Oturum birkaç yüz milisaniye içinde zaten yıkılır; bu arada açık kalan
    /// ekranların silinmiş kayıtlara dokunmaması için liste tazelenir.
    func handleAccountDeleted() {
        reloadLookups()
        profiles = []
        lastErrorMessage = nil
        dataVersion &+= 1
    }

    // MARK: - Ortak

    func clearError() { lastErrorMessage = nil }

    @discardableResult
    private func perform<T>(_ work: () throws -> T) -> Bool {
        do {
            _ = try work()
            dataVersion &+= 1
            lastErrorMessage = nil
            return true
        } catch {
            lastErrorMessage = error.localizedDescription
            return false
        }
    }
}
