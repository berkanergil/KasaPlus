import Foundation
import SwiftData

/// Planlanan ödeme ekleme / düzenleme taslağı.
struct PlannedPaymentDraft: Equatable, Sendable {
    var id: UUID?
    var title: String
    var amount: Double
    var currency: Currency
    var dueDate: Date
    var categoryID: UUID?
    var paymentMethod: PaymentMethod
    var note: String
    /// Fatura / belge fotoğrafı (JPEG).
    var receiptImageData: Data?
    var reminderEnabled: Bool
    var reminderOffsets: Set<ReminderOffset> = ReminderOffset.defaultSelection
    var reminderRepeat: ReminderRepeat = .none
    var isRecurring: Bool
    var recurrenceFrequency: RecurrenceFrequency
    var recurrenceEndDate: Date
    /// Kaydın yazılacağı profil. `nil` ise deponun etkin profili kullanılır.
    var profileID: UUID?

    static func empty(currency: Currency = .TRY, calendar: Calendar = .turkish) -> PlannedPaymentDraft {
        // Varsayılan vade: bir hafta sonrası, sabah 09:00
        let base = calendar.date(byAdding: .day, value: 7, to: .now) ?? .now
        let due = calendar.date(
            bySettingHour: 9, minute: 0, second: 0, of: base
        ) ?? base

        return PlannedPaymentDraft(
            id: nil,
            title: "",
            amount: 0,
            currency: currency,
            dueDate: due,
            categoryID: nil,
            paymentMethod: .bankTransfer,
            note: "",
            reminderEnabled: true,
            isRecurring: false,
            recurrenceFrequency: .monthly,
            recurrenceEndDate: calendar.date(byAdding: .year, value: 1, to: due) ?? due
        )
    }

    init(
        id: UUID? = nil,
        title: String,
        amount: Double,
        currency: Currency,
        dueDate: Date,
        categoryID: UUID?,
        paymentMethod: PaymentMethod,
        note: String,
        reminderEnabled: Bool,
        isRecurring: Bool = false,
        recurrenceFrequency: RecurrenceFrequency = .monthly,
        recurrenceEndDate: Date? = nil,
        profileID: UUID? = nil
    ) {
        self.id = id
        self.title = title
        self.amount = amount
        self.currency = currency
        self.dueDate = dueDate
        self.categoryID = categoryID
        self.paymentMethod = paymentMethod
        self.note = note
        self.reminderEnabled = reminderEnabled
        self.isRecurring = isRecurring
        self.recurrenceFrequency = recurrenceFrequency
        self.recurrenceEndDate = recurrenceEndDate
            ?? Calendar.turkish.date(byAdding: .year, value: 1, to: dueDate)
            ?? dueDate
        self.profileID = profileID
    }

    init(payment: PlannedPayment) {
        self.id = payment.id
        self.title = payment.title
        self.amount = payment.amount
        self.currency = payment.currency
        self.dueDate = payment.dueDate
        self.categoryID = payment.categoryID
        self.paymentMethod = payment.paymentMethod
        self.note = payment.note ?? ""
        self.receiptImageData = payment.hasReceipt ? payment.receiptImageData : nil
        self.reminderEnabled = payment.reminderEnabled
        self.reminderOffsets = payment.reminderOffsets
        self.reminderRepeat = payment.reminderRepeat
        self.isRecurring = payment.isRecurring
        self.recurrenceFrequency = payment.recurrenceFrequency ?? .monthly
        self.recurrenceEndDate = payment.recurrenceEndDate
            ?? Calendar.turkish.date(byAdding: .year, value: 1, to: payment.dueDate)
            ?? payment.dueDate
        self.profileID = payment.profileID
    }

    var isValid: Bool {
        amount > 0
        && categoryID != nil
        && !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        && (!isRecurring || dueDate <= recurrenceEndDate.endOfDay())
    }

    var recurrenceOccurrenceCount: Int {
        guard isRecurring else { return 0 }
        return recurrenceFrequency.occurrenceDates(from: dueDate, through: recurrenceEndDate).count
    }
}

@MainActor
protocol PlannedPaymentRepositoryProtocol: AnyObject {
    /// Sorguların ve yeni kayıtların bağlı olduğu profil. `nil`: tüm profiller.
    var scope: ProfileScope? { get set }
    func fetchAll() throws -> [PlannedPayment]
    func fetchPending() throws -> [PlannedPayment]
    /// Etkin profilden bağımsız sorgu; `nil` tüm profillerin ödemelerini döner
    /// (bildirimler tüm profiller için kurulur).
    func fetchPending(in scope: ProfileScope?) throws -> [PlannedPayment]
    func payment(id: UUID) throws -> PlannedPayment?
    @discardableResult func save(_ draft: PlannedPaymentDraft) throws -> PlannedPayment
    func delete(id: UUID) throws
    func postpone(id: UUID, to newDate: Date) throws
    /// Ödendi olarak işaretler ve karşılık gelen gider işlemini oluşturur.
    @discardableResult func markPaid(id: UUID, on date: Date) throws -> FinanceTransaction?
    func markPending(id: UUID) throws
}

@MainActor
final class SwiftDataPlannedPaymentRepository: PlannedPaymentRepositoryProtocol {

    private let context: ModelContext
    private let userID: String
    var scope: ProfileScope?

    init(context: ModelContext, userID: String, scope: ProfileScope? = nil) {
        self.context = context
        self.userID = userID
        self.scope = scope
    }

    func fetchAll() throws -> [PlannedPayment] {
        try fetchAll(in: scope)
    }

    private func fetchAll(in scope: ProfileScope?) throws -> [PlannedPayment] {
        let currentUserID = userID
        let descriptor = FetchDescriptor<PlannedPayment>(
            predicate: #Predicate { $0.userID == currentUserID && $0.isRemoved == false },
            sortBy: [SortDescriptor(\.dueDate, order: .forward)]
        )
        return try context.fetch(descriptor).filter { scope?.contains($0.profileID) ?? true }
    }

    func fetchPending() throws -> [PlannedPayment] {
        try fetchPending(in: scope)
    }

    func fetchPending(in scope: ProfileScope?) throws -> [PlannedPayment] {
        try fetchAll(in: scope).filter { $0.status == .pending }
    }

    func payment(id: UUID) throws -> PlannedPayment? {
        var descriptor = FetchDescriptor<PlannedPayment>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    @discardableResult
    func save(_ draft: PlannedPaymentDraft) throws -> PlannedPayment {
        guard draft.isValid, let categoryID = draft.categoryID else {
            throw RepositoryError.invalidDraft
        }

        let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedNote = draft.note.trimmingCharacters(in: .whitespacesAndNewlines)
        let bankID: UUID? = nil // banka bilgisi tutulmuyor

        if let id = draft.id, let existing = try payment(id: id) {
            existing.title = title
            existing.amount = draft.amount
            existing.currency = draft.currency
            existing.dueDate = draft.dueDate
            existing.categoryID = categoryID
            existing.paymentMethod = draft.paymentMethod
            existing.bankID = bankID
            existing.note = trimmedNote.isEmpty ? nil : trimmedNote
            existing.receiptImageData = draft.receiptImageData
            existing.hasReceipt = draft.receiptImageData != nil
            existing.reminderEnabled = draft.reminderEnabled
            existing.reminderOffsets = draft.reminderOffsets
            existing.reminderRepeat = draft.reminderRepeat
            if let profileID = draft.profileID {
                existing.profileID = profileID
            } else if existing.profileID == nil {
                existing.profileID = scope?.profileID
            }
            updateRecurrence(on: existing, from: draft)

            if draft.isRecurring, existing.recurrenceGroupID == nil {
                let groupID = UUID()
                existing.recurrenceGroupID = groupID
                createFutureOccurrences(
                    from: draft,
                    after: existing.dueDate,
                    recurrenceGroupID: groupID,
                    categoryID: categoryID,
                    bankID: bankID,
                    trimmedNote: trimmedNote
                )
            }
            existing.updatedAt = .now
            try context.save()
            return existing
        }

        let recurrenceGroupID = draft.isRecurring ? UUID() : nil
        let dates = draft.isRecurring
            ? draft.recurrenceFrequency.occurrenceDates(from: draft.dueDate, through: draft.recurrenceEndDate)
            : [draft.dueDate]
        guard let firstDate = dates.first else { throw RepositoryError.invalidDraft }

        let created = makePayment(
            from: draft,
            dueDate: firstDate,
            categoryID: categoryID,
            bankID: bankID,
            trimmedNote: trimmedNote,
            recurrenceGroupID: recurrenceGroupID
        )
        // Fotoğraf yalnızca ilk kayda eklenir; tekrarlara kopyalanmaz.
        created.receiptImageData = draft.receiptImageData
        created.hasReceipt = draft.receiptImageData != nil
        context.insert(created)

        for dueDate in dates.dropFirst() {
            context.insert(makePayment(
                from: draft,
                dueDate: dueDate,
                categoryID: categoryID,
                bankID: bankID,
                trimmedNote: trimmedNote,
                recurrenceGroupID: recurrenceGroupID
            ))
        }
        try context.save()
        return created
    }

    private func updateRecurrence(on payment: PlannedPayment, from draft: PlannedPaymentDraft) {
        guard draft.isRecurring else {
            payment.recurrenceGroupID = nil
            payment.recurrenceFrequency = nil
            payment.recurrenceEndDate = nil
            return
        }
        payment.recurrenceFrequency = draft.recurrenceFrequency
        payment.recurrenceEndDate = draft.recurrenceEndDate
    }

    private func makePayment(
        from draft: PlannedPaymentDraft,
        dueDate: Date,
        categoryID: UUID,
        bankID: UUID?,
        trimmedNote: String,
        recurrenceGroupID: UUID?
    ) -> PlannedPayment {
        let payment = PlannedPayment(
            title: draft.title.trimmingCharacters(in: .whitespacesAndNewlines),
            amount: draft.amount,
            currency: draft.currency,
            dueDate: dueDate,
            categoryID: categoryID,
            paymentMethod: draft.paymentMethod,
            bankID: bankID,
            note: trimmedNote.isEmpty ? nil : trimmedNote,
            profileID: draft.profileID ?? scope?.profileID,
            reminderEnabled: draft.reminderEnabled,
            recurrenceGroupID: recurrenceGroupID,
            recurrenceFrequency: draft.isRecurring ? draft.recurrenceFrequency : nil,
            recurrenceEndDate: draft.isRecurring ? draft.recurrenceEndDate : nil,
            userID: userID
        )
        payment.reminderOffsets = draft.reminderOffsets
        payment.reminderRepeat = draft.reminderRepeat
        return payment
    }

    private func createFutureOccurrences(
        from draft: PlannedPaymentDraft,
        after dueDate: Date,
        recurrenceGroupID: UUID,
        categoryID: UUID,
        bankID: UUID?,
        trimmedNote: String
    ) {
        let dates = draft.recurrenceFrequency.occurrenceDates(from: draft.dueDate, through: draft.recurrenceEndDate)
        for occurrenceDate in dates where occurrenceDate > dueDate {
            context.insert(makePayment(
                from: draft,
                dueDate: occurrenceDate,
                categoryID: categoryID,
                bankID: bankID,
                trimmedNote: trimmedNote,
                recurrenceGroupID: recurrenceGroupID
            ))
        }
    }

    func delete(id: UUID) throws {
        guard let target = try payment(id: id) else { throw RepositoryError.notFound }
        context.delete(target)
        try context.save()
    }

    func postpone(id: UUID, to newDate: Date) throws {
        guard let target = try payment(id: id) else { throw RepositoryError.notFound }
        target.dueDate = newDate
        target.status = .pending
        target.postponeCount += 1
        target.updatedAt = .now
        try context.save()
    }

    /// Planlanan ödemeyi gerçek bir gider işlemine dönüştürür.
    /// Zaten ödenmişse yeni işlem oluşturmaz (bildirim iki kez işlense bile güvenli).
    @discardableResult
    func markPaid(id: UUID, on date: Date) throws -> FinanceTransaction? {
        guard let target = try payment(id: id) else { throw RepositoryError.notFound }
        guard target.status != .paid else { return nil }

        let transaction = FinanceTransaction(
            amount: target.amount,
            date: date,
            type: .expense,
            currency: target.currency,
            paymentMethod: target.paymentMethod,
            categoryID: target.categoryID,
            note: [target.title, target.note].compactMap { $0 }.joined(separator: " — "),
            profileID: target.profileID,
            userID: target.userID
        )
        // Fatura fotoğrafı gider kaydına da geçer.
        if target.hasReceipt, let receipt = target.receiptImageData {
            transaction.receiptImageData = receipt
            transaction.hasReceipt = true
        }
        context.insert(transaction)

        target.status = .paid
        target.paidAt = date
        target.paidTransactionID = transaction.id
        target.updatedAt = .now

        try context.save()
        return transaction
    }

    /// "Ödendi" işaretini geri alır (oluşturulan gider işlemi de silinir).
    func markPending(id: UUID) throws {
        guard let target = try payment(id: id) else { throw RepositoryError.notFound }

        if let transactionID = target.paidTransactionID {
            var descriptor = FetchDescriptor<FinanceTransaction>(
                predicate: #Predicate { $0.id == transactionID }
            )
            descriptor.fetchLimit = 1
            if let transaction = try context.fetch(descriptor).first {
                context.delete(transaction)
            }
        }

        target.status = .pending
        target.paidAt = nil
        target.paidTransactionID = nil
        target.updatedAt = .now
        try context.save()
    }
}
