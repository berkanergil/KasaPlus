import Foundation
import SwiftData

/// Aylık harcama limiti. Bir profilin tüm giderleri (`categoryID == nil`) ya da
/// tek bir gider kategorisi için tanımlanır; tutar profilin ana para birimindedir.
///
/// CloudKit kısıtları nedeniyle tüm alanların varsayılan değeri vardır, ilişki
/// yerine düz kimlik tutulur.
@Model
final class Budget {
    var id: UUID = UUID()

    /// Bütçenin ait olduğu profil (`Profile.id`).
    var profileID: UUID?
    /// `nil`: profilin tüm giderleri.
    var categoryID: UUID?
    /// Aylık limit.
    var amount: Double = 0.0
    /// Limitin girildiği para birimi (`Currency.rawValue`). Profilin para birimi
    /// sonradan değişirse limit kurla çevrilir.
    var currencyRaw: String?

    // MARK: - Çoklu kullanıcı / senkronizasyon alanları

    var userID: String = ""
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now
    var isRemoved: Bool = false
    var syncedAt: Date?

    init(
        id: UUID = UUID(),
        profileID: UUID?,
        categoryID: UUID?,
        amount: Double,
        userID: String,
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.profileID = profileID
        self.categoryID = categoryID
        self.amount = amount
        self.userID = userID
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}
