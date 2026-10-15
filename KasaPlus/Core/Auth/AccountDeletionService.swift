import Foundation
import SwiftData

/// Hesap silme (App Store Review Guideline 5.1.1(v)).
///
/// Uygulama hesap oluşturmayı desteklediği için hesabın uygulama içinden
/// kalıcı olarak silinebilmesi gerekir. Kasa+ sunucusuz çalışır: kullanıcıya
/// ait her şey cihazdaki SwiftData deposunda, Keychain'de ve UserDefaults'ta
/// tutulur — dolayısıyla silme de tamamen cihazda yapılır. SwiftData konteyneri
/// CloudKit ile eşitlendiği için silinen kayıtlar iCloud'daki kopyadan ve
/// kullanıcının diğer cihazlarından da kaldırılır.
enum AccountDeletionService {

    /// Silinecek kayıtların özeti — onay ekranında kullanıcıya gösterilir.
    struct Summary: Equatable, Sendable {
        var transactions: Int = 0
        var plannedPayments: Int = 0
        var categories: Int = 0
        var banks: Int = 0
        var profiles: Int = 0
    }

    enum DeletionError: LocalizedError {
        case storeFailure(String)

        var errorDescription: String? {
            switch self {
            case .storeFailure(let message):
                return L10n.format("Hesap silinemedi: %@", message)
            }
        }
    }

    // MARK: - Özet

    @MainActor
    static func summary(userID: String, context: ModelContext) -> Summary {
        Summary(
            transactions: (try? context.fetchCount(transactionDescriptor(userID))) ?? 0,
            plannedPayments: (try? context.fetchCount(plannedPaymentDescriptor(userID))) ?? 0,
            categories: (try? context.fetchCount(categoryDescriptor(userID))) ?? 0,
            banks: (try? context.fetchCount(bankDescriptor(userID))) ?? 0,
            profiles: (try? SwiftDataProfileRepository(context: context, userID: userID).fetchAll().count) ?? 0
        )
    }

    // MARK: - Silme

    /// Kullanıcıya ait tüm verileri ve tercihleri kalıcı olarak siler.
    ///
    /// Silme iki adıma ayrılmıştır: bu adım veriyi yok eder, `finalizeSignOut`
    /// ise Keychain'deki oturumu kapatır. Araya kullanıcıya gösterilen "hesabınız
    /// silindi" onayı girer; oturum hemen kapatılsaydı ekran, uygulama giriş
    /// ekranına döndüğü an kaybolurdu.
    @MainActor
    static func deleteUserData(
        userID: String,
        context: ModelContext,
        notificationService: NotificationService,
        lockService: BiometricLockService,
        settings: AppSettings
    ) throws {
        // Kayıtlar tek tek silinir (toplu silme yerine): CloudKit aynalaması
        // yalnızca nesne bazlı silmeleri güvenilir biçimde buluta taşır.
        delete(try? context.fetch(transactionDescriptor(userID)), from: context)
        delete(try? context.fetch(plannedPaymentDescriptor(userID)), from: context)
        delete(try? context.fetch(categoryDescriptor(userID)), from: context)
        delete(try? context.fetch(bankDescriptor(userID)), from: context)
        // Tüm profiller silinir (yalnızca etkin olan değil).
        delete(try? context.fetch(profileDescriptor(userID)), from: context)
        delete(try? context.fetch(FetchDescriptor<Budget>(predicate: #Predicate { $0.userID == userID })), from: context)

        do {
            try context.save()
        } catch {
            context.rollback()
            throw DeletionError.storeFailure(error.localizedDescription)
        }

        ActiveProfilePreference.save(nil, userID: userID)
        notificationService.cancelAll()
        lockService.resetForAccountDeletion()
        settings.resetForAccountDeletion()
    }

    /// Silmenin son adımı: saklanan oturumu kaldırır, uygulama giriş ekranına döner.
    /// Veri silindikten sonra mutlaka çağrılmalıdır.
    @MainActor
    static func finalizeSignOut(authService: AppleAuthService) {
        authService.deleteAccount()
    }

    // MARK: - Yardımcılar

    @MainActor
    private static func delete<T: PersistentModel>(_ items: [T]?, from context: ModelContext) {
        for item in items ?? [] {
            context.delete(item)
        }
    }

    private static func transactionDescriptor(_ userID: String) -> FetchDescriptor<FinanceTransaction> {
        FetchDescriptor<FinanceTransaction>(predicate: #Predicate { $0.userID == userID })
    }

    private static func plannedPaymentDescriptor(_ userID: String) -> FetchDescriptor<PlannedPayment> {
        FetchDescriptor<PlannedPayment>(predicate: #Predicate { $0.userID == userID })
    }

    private static func categoryDescriptor(_ userID: String) -> FetchDescriptor<Category> {
        FetchDescriptor<Category>(predicate: #Predicate { $0.userID == userID })
    }

    private static func bankDescriptor(_ userID: String) -> FetchDescriptor<Bank> {
        FetchDescriptor<Bank>(predicate: #Predicate { $0.userID == userID })
    }

    private static func profileDescriptor(_ userID: String) -> FetchDescriptor<Profile> {
        FetchDescriptor<Profile>(predicate: #Predicate { $0.userID == userID })
    }
}
