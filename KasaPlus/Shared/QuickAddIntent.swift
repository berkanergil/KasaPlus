import AppIntents
import Foundation

// Kasa+'yı doğrudan yeni kayıt ekranıyla açan eylem. Hem uygulamada (Eylem
// Düğmesi, Kestirmeler, Siri) hem iOS widget eklentisinde (Kontrol Merkezi
// düğmesi) derlenir. Eylem uygulamayı öne getirir; istek App Group'ta saklanır
// ve uygulama açılınca kayıt ekranı gösterilir.

/// Hızlı kayıt türü.
enum QuickAddKind: String, AppEnum, Sendable {
    case expense
    case income

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Kayıt türü"
    static var caseDisplayRepresentations: [QuickAddKind: DisplayRepresentation] = [
        .expense: "Gider",
        .income: "Gelir",
    ]
}

struct OpenQuickAddIntent: AppIntent {
    static var title: LocalizedStringResource = "Hızlı Kayıt"
    static var description = IntentDescription("Kasa+'yı yeni gider ya da gelir ekranıyla açar.")
    static var openAppWhenRun = true

    @Parameter(title: "Tür", default: .expense)
    var kind: QuickAddKind

    init() {}

    init(kind: QuickAddKind) {
        self.kind = kind
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        QuickAddRequestStore.save(kind)
        NotificationCenter.default.post(name: QuickAddRequestStore.didRequestNotification, object: nil)
        return .result()
    }
}

/// Uygulama ile eklenti arasında bekleyen hızlı kayıt isteği.
enum QuickAddRequestStore {
    static let appGroup = "group.com.berkanergil.kasaplus"
    static let didRequestNotification = Notification.Name("KasaPlusQuickAddRequested")
    private static let key = "quickAdd.pending"

    /// Uygulama bağlantısı: kasaplus://add/expense, kasaplus://add/income
    static func url(for kind: QuickAddKind) -> URL {
        URL(string: "kasaplus://add/\(kind.rawValue)")!
    }

    static func kind(from url: URL) -> QuickAddKind? {
        guard url.scheme == "kasaplus", url.host == "add" else { return nil }
        return QuickAddKind(rawValue: url.lastPathComponent)
    }

    private static var defaults: UserDefaults {
        UserDefaults(suiteName: appGroup) ?? .standard
    }

    static func save(_ kind: QuickAddKind) {
        defaults.set(kind.rawValue, forKey: key)
    }

    /// Bekleyen isteği okur ve siler.
    static func consume() -> QuickAddKind? {
        guard let raw = defaults.string(forKey: key) else { return nil }
        defaults.removeObject(forKey: key)
        return QuickAddKind(rawValue: raw)
    }
}
