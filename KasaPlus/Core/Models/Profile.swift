import Foundation
import SwiftData

/// Kayıtları ayrı tutan profil (ör. "Kişisel", "İş").
///
/// İşlemler ve planlı ödemeler `profileID` ile bir profile bağlanır. Kategoriler ve
/// bankalar profiller arasında ortaktır; böylece her profil için aynı listeyi
/// yeniden kurmak gerekmez.
///
/// CloudKit kısıtları nedeniyle tüm alanların varsayılan değeri vardır ve
/// `@Attribute(.unique)` kullanılmaz. Aynı kimlikli profil iki cihazda ayrı ayrı
/// oluşursa (ör. ilk açılıştaki "Kişisel") `ProfileMigrator` çiftleri birleştirir.
@Model
final class Profile {
    var id: UUID = UUID()

    var name: String = ""
    /// Listelerdeki sıra
    var sortOrder: Int = 0
    /// İlk açılışta otomatik oluşturulan "Kişisel" profil mi?
    var isDefault: Bool = false
    /// Profilin raporlarda esas aldığı para birimi (`Currency.rawValue`).
    /// `nil` ise Ayarlar'daki varsayılan ana para birimi kullanılır.
    var mainCurrencyRaw: String?

    // MARK: - Çoklu kullanıcı / senkronizasyon alanları

    var userID: String = ""
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now
    var isRemoved: Bool = false
    var syncedAt: Date?

    init(
        id: UUID = UUID(),
        name: String,
        sortOrder: Int = 0,
        isDefault: Bool = false,
        userID: String,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        isRemoved: Bool = false,
        syncedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.sortOrder = sortOrder
        self.isDefault = isDefault
        self.userID = userID
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.isRemoved = isRemoved
        self.syncedAt = syncedAt
    }
}

extension Profile {
    /// Profile özel ana para birimi; yoksa `nil` (varsayılan kullanılır).
    var mainCurrency: Currency? {
        get { mainCurrencyRaw.flatMap(Currency.init(rawValue:)) }
        set { mainCurrencyRaw = newValue?.rawValue }
    }

    /// Otomatik oluşturulan "Kişisel" profilin sabit kimliği.
    ///
    /// Sabit olması, iki cihazın ilk açılışta birbirinden habersiz oluşturduğu
    /// varsayılan profillerin iCloud eşitlemesinden sonra aynı profil olarak
    /// tanınmasını sağlar; kayıtlar zaten bu kimliğe bağlı olduğu için çiftin
    /// silinmesi hiçbir kaydı sahipsiz bırakmaz.
    static let defaultProfileID = UUID(uuidString: "6B415341-504C-5553-0000-000000000001")!
}

/// Depo sorgularının hangi profille sınırlanacağı.
struct ProfileScope: Equatable, Sendable {
    let profileID: UUID
    /// Profili henüz atanmamış (eski sürümden ya da iCloud'dan yeni gelen) kayıtlar
    /// bu profile sayılsın mı? Yalnızca yedek (ilk) profil için `true`'dur.
    let includesUnassigned: Bool
    /// Bu cihazdaki profillerin kimlikleri. Verilirse, profili bu cihazda
    /// bulunmayan kayıtlar (ör. profili iCloud'dan henüz gelmemiş ya da silinmiş)
    /// gizlenmez; profili atanmamış kayıtlar gibi ilk profilde görünür.
    var knownProfileIDs: Set<UUID>? = nil

    func contains(_ id: UUID?) -> Bool {
        guard let id else { return includesUnassigned }
        if id == profileID { return true }
        if includesUnassigned, let knownProfileIDs, !knownProfileIDs.contains(id) { return true }
        return false
    }
}
