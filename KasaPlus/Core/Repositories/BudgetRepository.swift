import Foundation
import SwiftData

/// Bütçe ekleme / düzenleme taslağı.
struct BudgetDraft: Equatable, Sendable {
    var id: UUID?
    /// `nil`: tüm giderler.
    var categoryID: UUID?
    var amount: Double
    /// Limitin para birimi (kaydederken profilin o anki ana para birimi).
    var currency: Currency?

    init(id: UUID? = nil, categoryID: UUID? = nil, amount: Double = 0, currency: Currency? = nil) {
        self.id = id
        self.categoryID = categoryID
        self.amount = amount
        self.currency = currency
    }

    var isValid: Bool { amount > 0 }
}

@MainActor
protocol BudgetRepositoryProtocol: AnyObject {
    /// Profilin bütçeleri; profili olmayanlar yedek (ilk) profile sayılır.
    func fetch(in scope: ProfileScope) throws -> [Budget]
    @discardableResult func save(_ draft: BudgetDraft, profileID: UUID) throws -> Budget
    func delete(id: UUID) throws
}

@MainActor
final class SwiftDataBudgetRepository: BudgetRepositoryProtocol {

    private let context: ModelContext
    private let userID: String

    init(context: ModelContext, userID: String) {
        self.context = context
        self.userID = userID
    }

    func fetch(in scope: ProfileScope) throws -> [Budget] {
        let currentUserID = userID
        let descriptor = FetchDescriptor<Budget>(
            predicate: #Predicate { $0.userID == currentUserID && $0.isRemoved == false },
            sortBy: [SortDescriptor(\.createdAt, order: .forward)]
        )
        return try context.fetch(descriptor).filter { scope.contains($0.profileID) }
    }

    /// Aynı profil ve kategori için ikinci bir bütçe açılmaz; mevcut olan güncellenir.
    @discardableResult
    func save(_ draft: BudgetDraft, profileID: UUID) throws -> Budget {
        guard draft.isValid else { throw RepositoryError.invalidDraft }
        let scope = ProfileScope(profileID: profileID, includesUnassigned: false)
        let existing = try fetch(in: scope)

        let target = draft.id.flatMap { id in existing.first { $0.id == id } }
            ?? existing.first { $0.categoryID == draft.categoryID }
        if let target {
            target.categoryID = draft.categoryID
            target.amount = draft.amount
            target.currencyRaw = draft.currency?.rawValue
            target.updatedAt = .now
            try context.save()
            return target
        }

        let created = Budget(profileID: profileID, categoryID: draft.categoryID, amount: draft.amount, userID: userID)
        created.currencyRaw = draft.currency?.rawValue
        context.insert(created)
        try context.save()
        return created
    }

    func delete(id: UUID) throws {
        let currentUserID = userID
        var descriptor = FetchDescriptor<Budget>(predicate: #Predicate { $0.id == id && $0.userID == currentUserID })
        descriptor.fetchLimit = 1
        guard let target = try context.fetch(descriptor).first else { throw RepositoryError.notFound }
        context.delete(target)
        try context.save()
    }
}

// MARK: - Hesaplama

/// Bütçe dolma seviyesi; bildirimler eşik geçildiğinde bir kez gönderilir.
enum BudgetLevel: Int, Comparable, Sendable {
    case normal = 0
    /// %80 ve üstü
    case warning = 80
    /// %100 ve üstü
    case exceeded = 100

    init(ratio: Double) {
        switch ratio {
        case 1...: self = .exceeded
        case 0.8...: self = .warning
        default: self = .normal
        }
    }

    static func < (lhs: BudgetLevel, rhs: BudgetLevel) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// Bir bütçenin bu ayki durumu.
struct BudgetProgress: Identifiable, Equatable, Sendable {
    let id: UUID
    /// `nil`: tüm giderler.
    let categoryID: UUID?
    let limit: Double
    let spent: Double

    var ratio: Double { limit > 0 ? spent / limit : 0 }
    var level: BudgetLevel { BudgetLevel(ratio: ratio) }
    var remaining: Double { limit - spent }
}

/// Saf hesaplama: giderleri bütçelerle eşleştirir. Arayüzden ve veri
/// kaynağından bağımsızdır.
enum BudgetCalculator {

    struct Limit: Sendable {
        let id: UUID
        let categoryID: UUID?
        let amount: Double
    }

    struct Expense: Sendable {
        let categoryID: UUID
        /// Ana para birimine çevrilmiş tutar.
        let value: Double
    }

    /// Toplam bütçe önce, kategori bütçeleri doluluk oranına göre sıralı.
    static func progress(limits: [Limit], expenses: [Expense]) -> [BudgetProgress] {
        let total = expenses.reduce(0) { $0 + $1.value }
        var byCategory: [UUID: Double] = [:]
        for expense in expenses {
            byCategory[expense.categoryID, default: 0] += expense.value
        }
        let items = limits.map { limit in
            BudgetProgress(
                id: limit.id,
                categoryID: limit.categoryID,
                limit: limit.amount,
                spent: limit.categoryID.map { byCategory[$0] ?? 0 } ?? total
            )
        }
        return items.sorted { lhs, rhs in
            if (lhs.categoryID == nil) != (rhs.categoryID == nil) { return lhs.categoryID == nil }
            return lhs.ratio > rhs.ratio
        }
    }
}
