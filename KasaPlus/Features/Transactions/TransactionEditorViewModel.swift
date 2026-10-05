import Foundation
import Observation
import TipKit

/// Kayıt ekranındaki tek satır (çoklu girişte her işlem bir satırdır).
struct TransactionEntryRow: Identifiable, Equatable {
    let id = UUID()
    var draft: TransactionDraft
    /// Tarih, ödeme yöntemi gibi ikincil alanlar açık mı?
    var showsDetails = false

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

    @ObservationIgnored private let session: AppSession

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
            self.rows = [TransactionEntryRow(draft: TransactionDraft(transaction: transaction), showsDetails: true)]
            self.type = transaction.type
            self.isEditing = true
        }
    }

    var title: String {
        isEditing ? L10n.text("İşlemi Düzenle") : (type == .income ? L10n.text("Gelir Ekle") : L10n.text("Gider Ekle"))
    }

    var availableCategories: [Category] {
        session.categories(for: type)
    }

    var availableBanks: [Bank] { session.banks }

    /// Kategori listesi boşsa kullanıcıyı yönlendirmek için.
    var hasNoCategories: Bool { availableCategories.isEmpty }

    // MARK: - Satırlar

    /// Yeni satır bir öncekinin tarih, para birimi, ödeme yöntemi, banka ve
    /// kategorisini devralır; art arda benzer kayıtlar hızlı girilir.
    @discardableResult
    func addRow() -> UUID {
        var draft = rows.last?.draft ?? TransactionDraft.empty(type: type)
        draft.amount = 0
        draft.note = ""
        draft.isRecurring = false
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

    /// Ödeme yöntemi değiştiğinde banka alanını tutarlı tut.
    func paymentMethodDidChange(rowID: UUID) {
        guard let index = index(of: rowID) else { return }
        if rows[index].draft.paymentMethod.requiresBank {
            if rows[index].draft.bankID == nil || !availableBanks.contains(where: { $0.id == rows[index].draft.bankID }) {
                rows[index].draft.bankID = availableBanks.first?.id
            }
        } else {
            rows[index].draft.bankID = nil
        }
    }

    /// Tür değiştiğinde satırların kategorisi o türe ait ilk kategoriye taşınır.
    func typeDidChange() {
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
            errorMessage = filled.count <= 1
                ? L10n.text("Lütfen tutar girin ve bir kategori seçin.")
                : L10n.format("%lld satırda tutar ya da kategori eksik. İşaretli satırları düzeltin.", invalidCount)
            return false
        }

        let drafts = filled.map(\.draft)
        let success = drafts.count == 1 ? session.saveTransaction(drafts[0]) : session.saveTransactions(drafts)
        if !success {
            errorMessage = session.lastErrorMessage ?? L10n.text("Kayıt kaydedilemedi.")
        }
        return success
    }

    /// Sık kullanılan tutarları tek dokunuşla girmek için hızlı seçenekler.
    var quickAmounts: [Double] { [50, 100, 250, 500, 1000] }

    func applyQuickAmount(_ value: Double, rowID: UUID) {
        guard let index = index(of: rowID) else { return }
        rows[index].draft.amount += value
    }

    func clearAmount(rowID: UUID) {
        guard let index = index(of: rowID) else { return }
        rows[index].draft.amount = 0
    }
}
