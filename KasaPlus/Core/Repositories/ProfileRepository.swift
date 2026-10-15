import Foundation
import SwiftData

/// Profil ekleme / ad değiştirme taslağı.
struct ProfileDraft: Equatable, Sendable {
    var id: UUID?
    var name: String
    /// `nil`: Ayarlar'daki varsayılan ana para birimi.
    var mainCurrency: Currency?

    init(id: UUID? = nil, name: String, mainCurrency: Currency? = nil) {
        self.id = id
        self.name = name
        self.mainCurrency = mainCurrency
    }

    init(profile: Profile) {
        self.id = profile.id
        self.name = profile.name
        self.mainCurrency = profile.mainCurrency
    }

    var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// Profil silinirken içindeki kayıtlara ne olacağı.
enum ProfileDeletionPolicy: Equatable, Sendable {
    /// İşlemler ve planlı ödemeler başka bir profile taşınır.
    case moveRecords(to: UUID)
    /// İşlemler ve planlı ödemeler de kalıcı olarak silinir.
    case deleteRecords
}

@MainActor
protocol ProfileRepositoryProtocol: AnyObject {
    func fetchAll() throws -> [Profile]
    @discardableResult func save(_ draft: ProfileDraft) throws -> Profile
    func delete(id: UUID, policy: ProfileDeletionPolicy) throws
    /// Profile bağlı işlem ve planlı ödeme sayısı — silme onayında gösterilir.
    func recordCount(profileID: UUID) throws -> Int
}

@MainActor
final class SwiftDataProfileRepository: ProfileRepositoryProtocol {

    private let context: ModelContext
    private let userID: String

    init(context: ModelContext, userID: String) {
        self.context = context
        self.userID = userID
    }

    /// Profiller sıralı ve kimliğe göre tekilleştirilmiş olarak döner
    /// (aynı kimlikli çiftlerden en eskisi görünür; bkz. `ProfileMigrator`).
    func fetchAll() throws -> [Profile] {
        let currentUserID = userID
        let descriptor = FetchDescriptor<Profile>(
            predicate: #Predicate { $0.userID == currentUserID && $0.isRemoved == false },
            sortBy: [SortDescriptor(\.createdAt, order: .forward)]
        )
        var seen = Set<UUID>()
        let unique = try context.fetch(descriptor).filter { seen.insert($0.id).inserted }
        return unique.sorted { ($0.sortOrder, $0.createdAt) < ($1.sortOrder, $1.createdAt) }
    }

    private func profiles(id: UUID) throws -> [Profile] {
        let currentUserID = userID
        return try context.fetch(FetchDescriptor<Profile>(
            predicate: #Predicate { $0.id == id && $0.userID == currentUserID }
        ))
    }

    @discardableResult
    func save(_ draft: ProfileDraft) throws -> Profile {
        guard draft.isValid else { throw RepositoryError.invalidDraft }
        let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)

        if let id = draft.id, let existing = try profiles(id: id).first {
            // Çiftler (bkz. ProfileMigrator) aynı adı taşısın.
            for item in try profiles(id: id) {
                item.name = name
                item.mainCurrency = draft.mainCurrency
                item.updatedAt = .now
            }
            try context.save()
            return existing
        }

        let orders = (try? fetchAll())?.map(\.sortOrder) ?? []
        let created = Profile(name: name, sortOrder: (orders.max() ?? -1) + 1, userID: userID)
        created.mainCurrency = draft.mainCurrency
        context.insert(created)
        try context.save()
        return created
    }

    func delete(id: UUID, policy: ProfileDeletionPolicy) throws {
        let all = try fetchAll()
        guard all.count > 1 else { throw RepositoryError.lastProfile }
        guard all.contains(where: { $0.id == id }) else { throw RepositoryError.notFound }
        if case .moveRecords(let target) = policy {
            guard target != id, all.contains(where: { $0.id == target }) else { throw RepositoryError.notFound }
        }

        // Profili atanmamış eski kayıtlar ilk profile sayılır; o profil siliniyorsa
        // bu kayıtlar da onunla birlikte taşınır/silinir.
        let scope = ProfileScope(profileID: id, includesUnassigned: all.first?.id == id)
        let now = Date()

        for item in try userTransactions() where scope.contains(item.profileID) {
            switch policy {
            case .moveRecords(let target):
                item.profileID = target
                item.updatedAt = now
            case .deleteRecords:
                context.delete(item)
            }
        }
        for item in try userPlannedPayments() where scope.contains(item.profileID) {
            switch policy {
            case .moveRecords(let target):
                item.profileID = target
                item.updatedAt = now
            case .deleteRecords:
                context.delete(item)
            }
        }
        // Bütçeler kayıt değil ayardır; profil silinince onları da kaldırırız
        // (hedef profilde aynı kategoriye ikinci bir bütçe oluşmasın).
        let currentUserID = userID
        let target: UUID? = id
        let budgets = try context.fetch(FetchDescriptor<Budget>(
            predicate: #Predicate { $0.userID == currentUserID && $0.profileID == target }
        ))
        for budget in budgets {
            context.delete(budget)
        }
        for profile in try profiles(id: id) {
            context.delete(profile)
        }
        try context.save()
    }

    func recordCount(profileID: UUID) throws -> Int {
        let scope = ProfileScope(profileID: profileID, includesUnassigned: try fetchAll().first?.id == profileID)
        let transactions = try userTransactions().filter { scope.contains($0.profileID) }.count
        let planned = try userPlannedPayments().filter { scope.contains($0.profileID) }.count
        return transactions + planned
    }

    private func userTransactions() throws -> [FinanceTransaction] {
        let currentUserID = userID
        return try context.fetch(FetchDescriptor<FinanceTransaction>(
            predicate: #Predicate { $0.userID == currentUserID }
        ))
    }

    private func userPlannedPayments() throws -> [PlannedPayment] {
        let currentUserID = userID
        return try context.fetch(FetchDescriptor<PlannedPayment>(
            predicate: #Predicate { $0.userID == currentUserID }
        ))
    }
}

// MARK: - Aktif profil tercihi

/// Seçili profil cihazda (UserDefaults) kullanıcıya göre saklanır. Siri eylemleri ve
/// bildirim aksiyonları `AppSession` kurulmadan çalıştığı için de buradan okunur.
enum ActiveProfilePreference {

    private static func key(_ userID: String) -> String { "profile.active.\(userID)" }

    static func load(userID: String) -> UUID? {
        UserDefaults.standard.string(forKey: key(userID)).flatMap(UUID.init(uuidString:))
    }

    static func save(_ id: UUID?, userID: String) {
        UserDefaults.standard.set(id?.uuidString, forKey: key(userID))
    }

    /// Kayıtlı tercih geçerli değilse (profil silinmişse) ilk profile düşer.
    static func resolve(userID: String, profiles: [Profile]) -> ProfileScope? {
        guard let fallback = profiles.first else { return nil }
        let stored = load(userID: userID)
        let active = profiles.first { $0.id == stored } ?? fallback
        return ProfileScope(
            profileID: active.id,
            includesUnassigned: active.id == fallback.id,
            knownProfileIDs: Set(profiles.map(\.id))
        )
    }
}
