import Foundation
import SwiftData

// MARK: - Filtre & taslak modelleri

/// İşlem listesinde ve raporlarda kullanılan filtre kriterleri.
struct TransactionFilter: Equatable, Sendable {
    var dateRange: ClosedRange<Date>?
    var types: Set<TransactionType> = []
    var categoryIDs: Set<UUID> = []
    var paymentMethods: Set<PaymentMethod> = []
    var currencies: Set<Currency> = []
    var searchText: String = ""

    static let all = TransactionFilter()

    var isActive: Bool {
        !types.isEmpty || !categoryIDs.isEmpty || !paymentMethods.isEmpty
        || !currencies.isEmpty || !searchText.isEmpty
    }

    var activeCriteriaCount: Int {
        var count = 0
        if !types.isEmpty { count += 1 }
        if !categoryIDs.isEmpty { count += 1 }
        if !paymentMethods.isEmpty { count += 1 }
        if !currencies.isEmpty { count += 1 }
        if !searchText.isEmpty { count += 1 }
        return count
    }

    mutating func reset() {
        types = []
        categoryIDs = []
        paymentMethods = []
        currencies = []
        searchText = ""
    }
}

/// Ekranlardan repository'ye taşınan düzenlenebilir işlem verisi.
/// `id` nil ise yeni kayıt, dolu ise güncelleme yapılır.
struct TransactionDraft: Equatable, Sendable {
    var id: UUID?
    var amount: Double
    var date: Date
    var type: TransactionType
    var currency: Currency
    var paymentMethod: PaymentMethod
    var categoryID: UUID?
    var note: String
    var isRecurring: Bool
    var recurrenceFrequency: RecurrenceFrequency
    var recurrenceEndDate: Date
    /// Kaydın yazılacağı profil. `nil` ise deponun etkin profili kullanılır
    /// (düzenlemede kayıt kendi profilinde kalır).
    var profileID: UUID?
    /// Fiş fotoğrafı (JPEG).
    var receiptImageData: Data?

    static func empty(
        type: TransactionType = .expense,
        currency: Currency = .TRY,
        calendar: Calendar = .turkish
    ) -> TransactionDraft {
        TransactionDraft(
            id: nil,
            amount: 0,
            date: .now,
            type: type,
            currency: currency,
            paymentMethod: .cash,
            categoryID: nil,
            note: "",
            isRecurring: false,
            recurrenceFrequency: .monthly,
            recurrenceEndDate: calendar.date(byAdding: .year, value: 1, to: .now) ?? .now
        )
    }

    init(
        id: UUID? = nil,
        amount: Double,
        date: Date,
        type: TransactionType,
        currency: Currency,
        paymentMethod: PaymentMethod,
        categoryID: UUID?,
        note: String,
        isRecurring: Bool = false,
        recurrenceFrequency: RecurrenceFrequency = .monthly,
        recurrenceEndDate: Date? = nil,
        profileID: UUID? = nil
    ) {
        self.id = id
        self.amount = amount
        self.date = date
        self.type = type
        self.currency = currency
        self.paymentMethod = paymentMethod
        self.categoryID = categoryID
        self.note = note
        self.isRecurring = isRecurring
        self.recurrenceFrequency = recurrenceFrequency
        self.recurrenceEndDate = recurrenceEndDate
            ?? Calendar.turkish.date(byAdding: .year, value: 1, to: date)
            ?? date
        self.profileID = profileID
    }

    init(transaction: FinanceTransaction) {
        self.id = transaction.id
        self.amount = transaction.amount
        self.date = transaction.date
        self.type = transaction.type
        self.currency = transaction.currency
        self.paymentMethod = transaction.paymentMethod
        self.categoryID = transaction.categoryID
        self.note = transaction.note ?? ""
        self.isRecurring = transaction.isRecurring
        self.recurrenceFrequency = transaction.recurrenceFrequency ?? .monthly
        self.recurrenceEndDate = transaction.recurrenceEndDate
            ?? Calendar.turkish.date(byAdding: .year, value: 1, to: transaction.date)
            ?? transaction.date
        self.profileID = transaction.profileID
        // Fotoğraf yalnızca kayıtta varsa yüklenir (ayrı dosyadan okunur).
        self.receiptImageData = transaction.hasReceipt ? transaction.receiptImageData : nil
    }

    var isValid: Bool {
        amount > 0
        && categoryID != nil
        && (!isRecurring || date <= recurrenceEndDate.endOfDay())
    }

    var recurrenceOccurrenceCount: Int {
        guard isRecurring else { return 0 }
        return recurrenceFrequency.occurrenceDates(from: date, through: recurrenceEndDate).count
    }
}

enum RepositoryError: LocalizedError {
    case invalidDraft
    case notFound
    case lastProfile

    var errorDescription: String? {
        switch self {
        case .invalidDraft: return L10n.text("Kayıt eksik. Tutar ve kategori zorunludur.")
        case .notFound: return L10n.text("Kayıt bulunamadı.")
        case .lastProfile: return L10n.text("Son kalan profil silinemez.")
        }
    }
}

// MARK: - Protokol

/// İşlem verisine erişim soyutlaması. Üst katmanlar (ViewModel'ler) yalnızca bu
/// protokolü bilir; veri kaynağı değişse bile etkilenmezler (PRD 7.2).
@MainActor
protocol TransactionRepositoryProtocol: AnyObject {
    /// Sorguların ve yeni kayıtların bağlı olduğu profil. `nil`: tüm profiller.
    var scope: ProfileScope? { get set }
    func fetch(_ filter: TransactionFilter) throws -> [FinanceTransaction]
    /// Etkin profilden bağımsız olarak verilen profilin kayıtları (ör. Watch özeti).
    func fetch(_ filter: TransactionFilter, in scope: ProfileScope?) throws -> [FinanceTransaction]
    func transaction(id: UUID) throws -> FinanceTransaction?
    @discardableResult func save(_ draft: TransactionDraft) throws -> FinanceTransaction
    /// Birden çok kaydı tek seferde kaydeder; biri geçersizse hiçbiri kaydedilmez.
    func saveAll(_ drafts: [TransactionDraft]) throws
    func delete(id: UUID) throws
    func earliestTransactionDate() throws -> Date?
}

// MARK: - SwiftData implementasyonu

@MainActor
final class SwiftDataTransactionRepository: TransactionRepositoryProtocol {
    private let context: ModelContext
    private let userID: String
    var scope: ProfileScope?

    init(context: ModelContext, userID: String, scope: ProfileScope? = nil) {
        self.context = context
        self.userID = userID
        self.scope = scope
    }

    func fetch(_ filter: TransactionFilter) throws -> [FinanceTransaction] {
        try fetch(filter, in: scope)
    }

    func fetch(_ filter: TransactionFilter, in scope: ProfileScope?) throws -> [FinanceTransaction] {
        // Tarih aralığı sorguya, diğer kriterler bellekte uygulanır:
        // günlük kullanımda kayıt sayısı küçüktür ve #Predicate'in sınırlarına takılmayız.
        let currentUserID = userID
        var descriptor: FetchDescriptor<FinanceTransaction>

        if let range = filter.dateRange {
            let lower = range.lowerBound
            let upper = range.upperBound
            descriptor = FetchDescriptor<FinanceTransaction>(
                predicate: #Predicate { item in
                    item.userID == currentUserID &&
                    item.isRemoved == false &&
                    item.date >= lower &&
                    item.date <= upper
                },
                sortBy: [SortDescriptor(\.date, order: .reverse), SortDescriptor(\.createdAt, order: .reverse)]
            )
        } else {
            descriptor = FetchDescriptor<FinanceTransaction>(
                predicate: #Predicate { item in
                    item.userID == currentUserID && item.isRemoved == false
                },
                sortBy: [SortDescriptor(\.date, order: .reverse), SortDescriptor(\.createdAt, order: .reverse)]
            )
        }

        let results = try context.fetch(descriptor)
        let search = TransactionSearch(filter.searchText)
        // Arama kategori adına da bakar; adlar bir kez okunur.
        var categoryNames: [UUID: String] = [:]
        if search != nil {
            let categories = (try? context.fetch(FetchDescriptor<Category>())) ?? []
            for category in categories { categoryNames[category.id] = category.name }
        }
        return results.filter { item in
            guard scope?.contains(item.profileID) ?? true, matches(item, filter: filter) else { return false }
            return search?.matches(item, categoryName: categoryNames[item.categoryID]) ?? true
        }
    }

    private func matches(_ item: FinanceTransaction, filter: TransactionFilter) -> Bool {
        if !filter.types.isEmpty, !filter.types.contains(item.type) { return false }
        if !filter.categoryIDs.isEmpty, !filter.categoryIDs.contains(item.categoryID) { return false }
        if !filter.paymentMethods.isEmpty, !filter.paymentMethods.contains(item.paymentMethod) { return false }
        if !filter.currencies.isEmpty, !filter.currencies.contains(item.currency) { return false }
        return true
    }

    func transaction(id: UUID) throws -> FinanceTransaction? {
        var descriptor = FetchDescriptor<FinanceTransaction>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    @discardableResult
    func save(_ draft: TransactionDraft) throws -> FinanceTransaction {
        let item = try apply(draft)
        try context.save()
        return item
    }

    func saveAll(_ drafts: [TransactionDraft]) throws {
        guard drafts.allSatisfy(\.isValid) else { throw RepositoryError.invalidDraft }
        do {
            for draft in drafts {
                try apply(draft)
            }
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    /// Taslağı bağlama işler; kaydetmeyi çağıran yapar.
    @discardableResult
    private func apply(_ draft: TransactionDraft) throws -> FinanceTransaction {
        guard draft.isValid, let categoryID = draft.categoryID else {
            throw RepositoryError.invalidDraft
        }

        let trimmedNote = draft.note.trimmingCharacters(in: .whitespacesAndNewlines)
        // Banka bilgisi artık tutulmuyor (düzenlenen eski kayıtlardan da kalkar).
        let bankID: UUID? = nil

        if let id = draft.id, let existing = try transaction(id: id) {
            existing.amount = draft.amount
            existing.date = draft.date
            existing.type = draft.type
            existing.currency = draft.currency
            existing.paymentMethod = draft.paymentMethod
            existing.categoryID = categoryID
            existing.bankID = bankID
            existing.note = trimmedNote.isEmpty ? nil : trimmedNote
            existing.receiptImageData = draft.receiptImageData
            existing.hasReceipt = draft.receiptImageData != nil
            if let profileID = draft.profileID {
                existing.profileID = profileID
            } else if existing.profileID == nil {
                existing.profileID = scope?.profileID
            }
            updateRecurrence(on: existing, from: draft)

            // Tekil bir kayda sonradan tekrarlama eklenirse başlangıç tarihinden
            // sonraki dönemleri de oluştur. Var olan tekrar grubunu düzenlerken
            // yeni kayıt üretmeyerek çift kayıt oluşmasını engelleriz.
            if draft.isRecurring, existing.recurrenceGroupID == nil {
                let groupID = UUID()
                existing.recurrenceGroupID = groupID
                createFutureOccurrences(
                    from: draft,
                    after: existing.date,
                    recurrenceGroupID: groupID,
                    categoryID: categoryID,
                    bankID: bankID,
                    trimmedNote: trimmedNote
                )
            }
            existing.updatedAt = .now
            return existing
        }

        let recurrenceGroupID = draft.isRecurring ? UUID() : nil
        let dates = draft.isRecurring
            ? draft.recurrenceFrequency.occurrenceDates(from: draft.date, through: draft.recurrenceEndDate)
            : [draft.date]
        guard let firstDate = dates.first else { throw RepositoryError.invalidDraft }

        let item = makeTransaction(
            from: draft,
            date: firstDate,
            categoryID: categoryID,
            bankID: bankID,
            trimmedNote: trimmedNote,
            recurrenceGroupID: recurrenceGroupID
        )
        context.insert(item)

        for date in dates.dropFirst() {
            context.insert(makeTransaction(
                from: draft,
                date: date,
                categoryID: categoryID,
                bankID: bankID,
                trimmedNote: trimmedNote,
                recurrenceGroupID: recurrenceGroupID
            ))
        }
        return item
    }

    private func updateRecurrence(on item: FinanceTransaction, from draft: TransactionDraft) {
        guard draft.isRecurring else {
            item.recurrenceGroupID = nil
            item.recurrenceFrequency = nil
            item.recurrenceEndDate = nil
            return
        }
        item.recurrenceFrequency = draft.recurrenceFrequency
        item.recurrenceEndDate = draft.recurrenceEndDate
    }

    private func makeTransaction(
        from draft: TransactionDraft,
        date: Date,
        categoryID: UUID,
        bankID: UUID?,
        trimmedNote: String,
        recurrenceGroupID: UUID?
    ) -> FinanceTransaction {
        let item = FinanceTransaction(
            amount: draft.amount,
            date: date,
            type: draft.type,
            currency: draft.currency,
            paymentMethod: draft.paymentMethod,
            categoryID: categoryID,
            bankID: bankID,
            note: trimmedNote.isEmpty ? nil : trimmedNote,
            profileID: draft.profileID ?? scope?.profileID,
            recurrenceGroupID: recurrenceGroupID,
            recurrenceFrequency: draft.isRecurring ? draft.recurrenceFrequency : nil,
            recurrenceEndDate: draft.isRecurring ? draft.recurrenceEndDate : nil,
            userID: userID
        )
        // Tekrarlayan kayıtlarda fiş yalnızca ilk kayda eklenir.
        if date == draft.date, let receipt = draft.receiptImageData {
            item.receiptImageData = receipt
            item.hasReceipt = true
        }
        return item
    }

    private func createFutureOccurrences(
        from draft: TransactionDraft,
        after date: Date,
        recurrenceGroupID: UUID,
        categoryID: UUID,
        bankID: UUID?,
        trimmedNote: String
    ) {
        let dates = draft.recurrenceFrequency.occurrenceDates(from: draft.date, through: draft.recurrenceEndDate)
        for occurrenceDate in dates where occurrenceDate > date {
            context.insert(makeTransaction(
                from: draft,
                date: occurrenceDate,
                categoryID: categoryID,
                bankID: bankID,
                trimmedNote: trimmedNote,
                recurrenceGroupID: recurrenceGroupID
            ))
        }
    }

    func delete(id: UUID) throws {
        guard let item = try transaction(id: id) else { throw RepositoryError.notFound }
        context.delete(item)
        try context.save()
    }

    func earliestTransactionDate() throws -> Date? {
        let currentUserID = userID
        var descriptor = FetchDescriptor<FinanceTransaction>(
            predicate: #Predicate { $0.userID == currentUserID && $0.isRemoved == false },
            sortBy: [SortDescriptor(\.date, order: .forward)]
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first?.date
    }
}

// MARK: - Arama

/// İşlem listesindeki arama: not, kategori adı ve tutarda arar.
///
/// - Türkçe harfler bağışlanır: "İnternet", "internet" ve "INTERNET" aynıdır;
///   "odeme" yazan "Ödeme"yi, "isik" yazan "Işık"ı bulur. (Düz `lowercased()`
///   "İ"yi "i̇" yapıp "I"yı "ı" yerine "i" yaptığı için bunlar kaçıyordu.)
/// - Ayrışık yazılmış harfler (ör. başka uygulamadan yapıştırılan "o" + "¨") de eşleşir.
/// - Kesme işaretleri yok sayılır: "migrostan" → "Migros'tan".
/// - Birden çok kelime sırası fark etmeksizin hepsi geçen kayıtları bulur:
///   "market migros" → "Migros market alışverişi".
/// - Yalnız rakamlardan oluşan kelime tutarda da aranır: "250" → ₺250,00 ya da ₺1.250,00.
struct TransactionSearch: Equatable {
    private let terms: [String]

    init?(_ text: String) {
        let terms = text
            .split(whereSeparator: { $0.isWhitespace })
            .map { Self.normalize(String($0)) }
            .filter { !$0.isEmpty }
        guard !terms.isEmpty else { return nil }
        self.terms = terms
    }

    func matches(_ item: FinanceTransaction, categoryName: String?) -> Bool {
        let haystack = Self.normalize([item.note ?? "", categoryName ?? ""].joined(separator: " "))
        let amountDigits = String(Int(item.amount.rounded(.down)))
        return terms.allSatisfy { term in
            if haystack.contains(term) { return true }
            return term.allSatisfy(\.isNumber) && amountDigits.contains(term)
        }
    }

    /// Harf büyüklüğü ve Türkçe işaretler olmadan karşılaştırılabilir biçim.
    static func normalize(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.count)
        for character in text {
            switch character {
            case "ı", "I", "İ", "i": result.append("i")
            case "ş", "Ş": result.append("s")
            case "ğ", "Ğ": result.append("g")
            case "ü", "Ü": result.append("u")
            case "ö", "Ö": result.append("o")
            case "ç", "Ç": result.append("c")
            // Kesme işareti yok sayılır: "Migros'tan", "Migros’tan" (iOS klavyesinin
            // eğik kesmesi) ve "migrostan" aynı kabul edilir.
            case "'", "’", "‘", "`", "´": continue
            default: result.append(character)
            }
        }
        // Kalan harfler (â, é…) için aksan ve büyük/küçük harf farkı da kaldırılır.
        return result.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }
}
