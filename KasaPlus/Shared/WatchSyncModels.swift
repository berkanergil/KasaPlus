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
struct WatchSnapshot: Codable, Equatable, Sendable {
    var isSignedIn: Bool
    var generatedAt: Date
    /// Toplamların para birimi (ana para birimi).
    var currencyCode: String
    /// Watch'tan eklenen kayıtların para birimi (yeni kayıt birimi).
    var entryCurrencyCode: String
    /// Örn. "Eylül 2026" — iPhone'un dil ayarıyla biçimlenir.
    var periodTitle: String
    var income: Double
    var expense: Double
    var upcoming: [WatchPlannedPayment]
    var recent: [WatchTransaction]
    var categories: [WatchCategory]

    var net: Double { income - expense }

    static let signedOut = WatchSnapshot(
        isSignedIn: false,
        generatedAt: .now,
        currencyCode: "TRY",
        entryCurrencyCode: "TRY",
        periodTitle: "",
        income: 0,
        expense: 0,
        upcoming: [],
        recent: [],
        categories: []
    )
}

/// Komplikasyonda görünen kısım. Komplikasyon güncellemeleri günlük bütçeyle
/// sınırlı olduğu için yalnızca bu değer değiştiğinde yenileme yapılır.
struct ComplicationContent: Equatable, Sendable {
    var net: Double
    var currencyCode: String
    var periodTitle: String
    var nextPayment: WatchPlannedPayment?

    init(_ snapshot: WatchSnapshot) {
        net = snapshot.isSignedIn ? snapshot.net : 0
        currencyCode = snapshot.currencyCode
        periodTitle = snapshot.periodTitle
        nextPayment = snapshot.upcoming.min { $0.dueDate < $1.dueDate }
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
        case addTransaction(isIncome: Bool, amount: Double, categoryID: UUID, date: Date)
        case markPlannedPaymentPaid(paymentID: UUID)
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
