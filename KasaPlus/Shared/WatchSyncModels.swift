import Foundation

// iPhone ile Apple Watch arasında WatchConnectivity üzerinden taşınan veriler.
// Bu dosya hem iOS hem watchOS hedefinde derlenir; yalnızca Foundation kullanır.
//
// Akış:
// - iPhone → Watch: `WatchSnapshot` (application context). Watch son özeti saklar,
//   iPhone erişilemezken de gösterir.
// - Watch → iPhone: `WatchCommand` (mesaj ya da kuyruklu userInfo). Her komutun
//   kimliği vardır; iPhone aynı komutu iki kez işlemez.

/// Watch'ta gösterilen özet. Tutarlar iPhone'da ana para birimine çevrilmiş gelir.
///
/// Her profilin özeti ayrı taşınır; böylece Watch'tan profil değiştirmek iPhone'a
/// ulaşmadan da anında görünür (seçim ayrıca iPhone'a bildirilir).
struct WatchSnapshot: Codable, Equatable, Sendable {
    var isSignedIn: Bool
    var generatedAt: Date
    /// Toplamların para birimi (ana para birimi).
    var currencyCode: String
    /// Watch'tan eklenen kayıtların para birimi (yeni kayıt birimi).
    var entryCurrencyCode: String
    /// Örn. "Eylül 2026" — iPhone'un dil ayarıyla biçimlenir.
    var periodTitle: String
    /// iPhone'daki etkin profil; Watch'tan değiştirilebilir.
    var activeProfileID: UUID?
    var profiles: [WatchProfile]
    var categories: [WatchCategory]

    /// Özet ve kayıt eklemenin bağlı olduğu profil.
    var activeProfile: WatchProfile? {
        profiles.first { $0.id == activeProfileID } ?? profiles.first
    }

    /// Etkin profilin bu ayki net bakiyesi (komplikasyon).
    var net: Double { activeProfile?.net ?? 0 }

    /// Etkin profilin toplamlarının para birimi.
    var activeCurrencyCode: String { activeProfile?.currencyCode ?? currencyCode }

    /// Etkin profilin özetini yerinde günceller (iyimser güncelleme).
    mutating func updateActiveProfile(_ update: (inout WatchProfile) -> Void) {
        guard let index = profiles.firstIndex(where: { $0.id == activeProfile?.id }) else { return }
        update(&profiles[index])
    }

    static let signedOut = WatchSnapshot(
        isSignedIn: false,
        generatedAt: .now,
        currencyCode: "TRY",
        entryCurrencyCode: "TRY",
        periodTitle: "",
        activeProfileID: nil,
        profiles: [],
        categories: []
    )
}

/// Bir profilin Watch özeti: bu ay ve bugün toplamları, yaklaşan ödemeler, son kayıtlar.
struct WatchProfile: Codable, Hashable, Identifiable, Sendable {
    var id: UUID
    var name: String
    /// Profilin toplamlarının para birimi (profile özel ana para birimi).
    /// Eski özetlerde yoktur; o zaman `WatchSnapshot.currencyCode` kullanılır.
    var currencyCode: String? = nil
    var income: Double
    var expense: Double
    var todayIncome: Double
    var todayExpense: Double
    var upcoming: [WatchPlannedPayment]
    var recent: [WatchTransaction]

    var net: Double { income - expense }
    var todayNet: Double { todayIncome - todayExpense }
}

/// Komplikasyonda görünen kısım: net bakiye ve ana para birimi. Komplikasyon
/// güncellemeleri günlük bütçeyle sınırlı olduğu için yalnızca bunlar değiştiğinde
/// yenileme yapılır.
struct ComplicationContent: Equatable, Sendable {
    var net: Double
    var currencyCode: String

    init(_ snapshot: WatchSnapshot) {
        net = snapshot.isSignedIn ? snapshot.net : 0
        currencyCode = snapshot.activeCurrencyCode
    }
}

struct WatchCategory: Codable, Hashable, Identifiable, Sendable {
    var id: UUID
    var name: String
    var iconName: String
    var colorHex: String
    var isIncome: Bool
}

struct WatchPlannedPayment: Codable, Hashable, Identifiable, Sendable {
    var id: UUID
    var title: String
    var amount: Double
    var currencyCode: String
    var dueDate: Date
    var iconName: String
    var colorHex: String
}

struct WatchTransaction: Codable, Hashable, Identifiable, Sendable {
    var id: UUID
    var title: String
    var amount: Double
    var currencyCode: String
    var isIncome: Bool
    var date: Date
    var iconName: String
    var colorHex: String
}

/// Watch'tan iPhone'a gönderilen işlem.
struct WatchCommand: Codable, Equatable, Sendable {
    enum Action: Codable, Equatable, Sendable {
        /// `profileID` nil ise (eski Watch sürümü) iPhone'daki etkin profile yazılır.
        case addTransaction(isIncome: Bool, amount: Double, categoryID: UUID, date: Date, profileID: UUID?)
        case markPlannedPaymentPaid(paymentID: UUID)
        case switchProfile(profileID: UUID)
    }

    var id: UUID = UUID()
    var action: Action
}

enum WatchSyncKey {
    static let snapshot = "snapshot"
    static let command = "command"
    static let accepted = "accepted"
}

extension JSONEncoder {
    static let watchSync: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        return encoder
    }()
}

extension JSONDecoder {
    static let watchSync: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }()
}
