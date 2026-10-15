import Foundation
import Observation
import TipKit

/// Kayıt ekranındaki tek satır (çoklu girişte her işlem bir satırdır).
struct TransactionEntryRow: Identifiable, Equatable {
    let id = UUID()
    var draft: TransactionDraft
    /// Kullanıcı kategoriyi kendisi seçtiyse nota göre öneri yapılmaz.
    var isCategoryManual = false

    /// Tutarı ve notu boş satırlar kaydedilirken yok sayılır.
    var isBlank: Bool {
        draft.amount == 0 && draft.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// İşlem ekleme / düzenleme ekranının durumu.
///
/// Yeni kayıtta birden çok satır girilebilir; tek "Kaydet" hepsini birlikte kaydeder.
/// Düzenlemede tek satır vardır.
@MainActor
@Observable
final class TransactionEditorViewModel {

    var rows: [TransactionEntryRow]
    /// Tüm satırların türü (Gelir / Gider).
    var type: TransactionType
    var errorMessage: String?
    /// Kaydet denendikten sonra eksik satırlar işaretlenir.
    private(set) var showsValidation = false

    let isEditing: Bool

    /// Sık girilen kayıtlar (seçili türe göre).
    private(set) var favorites: [FavoriteEntry] = []

    @ObservationIgnored private let session: AppSession
    @ObservationIgnored private var history: [EntrySuggestions.Record] = []
    @ObservationIgnored private var categoryIndex = EntrySuggestions.CategoryIndex()

    init(session: AppSession, mode: TransactionEditorView.Mode, defaultCurrency: Currency) {
        self.session = session
        switch mode {
        case .create(let type):
            var draft = TransactionDraft.empty(type: type, currency: defaultCurrency)
            draft.categoryID = session.categories(for: type).first?.id
            self.rows = [TransactionEntryRow(draft: draft)]
            self.type = type
            self.isEditing = false
        case .edit(let transaction):
            self.rows = [TransactionEntryRow(draft: TransactionDraft(transaction: transaction))]
            self.type = transaction.type
            self.isEditing = true
        }
        if !isEditing { loadSuggestions() }
        #if DEBUG
        if !isEditing, ScreenshotSeeder.screen == "coklu" { fillForScreenshot() }
        #endif
    }

    // MARK: - Öneriler (favoriler, kategori)

    /// Son 6 ayın kayıtlarından favorileri ve not → kategori eşleşmelerini çıkarır.
    private func loadSuggestions() {
        var filter = TransactionFilter()
        let now = Date()
        filter.dateRange = now.adding(.month, -6) ... now.endOfDay()
        history = session.fetchTransactions(filter).map { item in
            EntrySuggestions.Record(
                type: item.type,
                categoryID: item.categoryID,
                amount: item.amount,
                currency: item.currency,
                note: item.note,
                paymentMethod: item.paymentMethod,
                date: item.date
            )
        }
        categoryIndex = EntrySuggestions.categoryIndex(from: history)
        refreshFavorites()
    }

    private func refreshFavorites() {
        let categoryIDs = Set(availableCategories.map(\.id))
        favorites = EntrySuggestions.favorites(from: history, type: type)
            .filter { categoryIDs.contains($0.categoryID) }
    }

    #if DEBUG
    /// Çoklu giriş ekran görüntüsü: favoriden bir satır, fişten okunmuş bir satır.
    private func fillForScreenshot() {
        guard let id = rows.first?.id, let index = index(of: id) else { return }
        rows[index].draft.receiptImageData = ScreenshotSeeder.sampleReceipt()
        rows[index].draft.categoryID = availableCategories.first { $0.name == "Market" }?.id ?? rows[index].draft.categoryID
        rows[index].isCategoryManual = true
        applyReceipt(ReceiptScanResult(amount: 487.35, date: nil, merchant: "A101 Kadıköy"), rowID: id)
        rows[index].draft.date = Calendar.turkish.date(bySettingHour: 9, minute: 30, second: 0, of: .now) ?? .now
        if let coffee = favorites.first { applyFavorite(coffee) }
    }
    #endif

    /// Favori kaydı boş son satıra yazar; son satır doluysa yeni satır açar.
    func applyFavorite(_ favorite: FavoriteEntry) {
        if rows.last?.isBlank != true { addRow() }
        guard let index = rows.indices.last else { return }
        rows[index].draft.amount = favorite.amount
        rows[index].draft.currency = favorite.currency
        rows[index].draft.categoryID = favorite.categoryID
        rows[index].draft.note = favorite.note
        rows[index].draft.paymentMethod = favorite.paymentMethod
        rows[index].isCategoryManual = true
    }

    /// Not yazıldıkça, kategori elle seçilmediyse geçmişe göre kategori önerir.
    func noteDidChange(rowID: UUID) {
        guard !isEditing, let index = index(of: rowID), !rows[index].isCategoryManual,
              let suggestion = categoryIndex.suggestion(for: rows[index].draft.note, type: type),
              availableCategories.contains(where: { $0.id == suggestion })
        else { return }
        rows[index].draft.categoryID = suggestion
    }

    func categoryDidChange(rowID: UUID) {
        guard let index = index(of: rowID) else { return }
        rows[index].isCategoryManual = true
    }

    /// Fişten okunanları satıra uygular; kullanıcının girdiği değerlerin üstüne yazmaz.
    func applyReceipt(_ result: ReceiptScanResult, rowID: UUID) {
        guard let index = index(of: rowID) else { return }
        if rows[index].draft.amount == 0, let amount = result.amount {
            rows[index].draft.amount = amount
        }
        if let date = result.date, Calendar.turkish.isDateInToday(rows[index].draft.date), !Calendar.turkish.isDateInToday(date) {
            rows[index].draft.date = date
        }
        if rows[index].draft.note.trimmingCharacters(in: .whitespaces).isEmpty, let merchant = result.merchant {
            rows[index].draft.note = merchant.capitalized(with: Locale(identifier: "tr_TR"))
            noteDidChange(rowID: rowID)
        }
    }

    var title: String {
        isEditing ? L10n.text("İşlemi Düzenle") : (type == .income ? L10n.text("Gelir Ekle") : L10n.text("Gider Ekle"))
    }

    var availableCategories: [Category] {
        session.categories(for: type)
    }


    /// Kategori listesi boşsa kullanıcıyı yönlendirmek için.
    var hasNoCategories: Bool { availableCategories.isEmpty }

    // MARK: - Satırlar

    /// Yeni satır bir öncekinin tarih, para birimi, ödeme yöntemi ve
    /// kategorisini devralır; art arda benzer kayıtlar hızlı girilir.
    @discardableResult
    func addRow() -> UUID {
        var draft = rows.last?.draft ?? TransactionDraft.empty(type: type)
        draft.amount = 0
        draft.note = ""
        draft.receiptImageData = nil
        let row = TransactionEntryRow(draft: draft)
        rows.append(row)
        MultiEntryTip().invalidate(reason: .actionPerformed)
        return row.id
    }

    func removeRow(id: UUID) {
        guard rows.count > 1 else { return }
        rows.removeAll { $0.id == id }
    }

    func index(of id: UUID) -> Int? {
        rows.firstIndex { $0.id == id }
    }

    /// Kaydette işaretlenecek satır mı? Boş satırlar hata sayılmaz.
    func isInvalid(_ row: TransactionEntryRow) -> Bool {
        showsValidation && !row.isBlank && !row.draft.isValid
    }

    // MARK: - Alan değişiklikleri

    /// Tür değiştiğinde satırların kategorisi o türe ait ilk kategoriye taşınır.
    func typeDidChange() {
        if !isEditing { refreshFavorites() }
        let categories = availableCategories
        for index in rows.indices {
            rows[index].draft.type = type
            if let current = rows[index].draft.categoryID, categories.contains(where: { $0.id == current }) { continue }
            rows[index].draft.categoryID = categories.first?.id
        }
    }

    // MARK: - Kaydet

    var canSave: Bool {
        isEditing ? rows.first?.draft.isValid == true : rows.contains { !$0.isBlank }
    }

    @discardableResult
    func save() -> Bool {
        let filled = rows.filter { !$0.isBlank }
        let invalidCount = filled.filter { !$0.draft.isValid }.count
        guard !filled.isEmpty, invalidCount == 0 else {
            showsValidation = true
            Haptics.error()
            errorMessage = filled.count <= 1
                ? L10n.text("Lütfen tutar girin ve bir kategori seçin.")
                : L10n.format("%lld satırda tutar ya da kategori eksik. İşaretli satırları düzeltin.", invalidCount)
            return false
        }

        let drafts = filled.map(\.draft)
        let success = drafts.count == 1 ? session.saveTransaction(drafts[0]) : session.saveTransactions(drafts)
        if success {
            Haptics.success()
        } else {
            Haptics.error()
            errorMessage = session.lastErrorMessage ?? L10n.text("Kayıt kaydedilemedi.")
        }
        return success
    }
}
