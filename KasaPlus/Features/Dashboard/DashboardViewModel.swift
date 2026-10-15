import Foundation
import Observation

/// Bir para biriminin "hesabı": tüm zamanların net bakiyesi, bu ayki giriş/çıkış
/// ve ödeme yöntemlerine göre dağılım. Tutarlar o para biriminde kalır; farklı
/// para birimleri birbirine çevrilip karıştırılmaz.
struct CurrencyAsset: Identifiable, Equatable {
    struct MethodBalance: Identifiable, Equatable {
        let method: PaymentMethod
        let balance: Double
        var id: PaymentMethod { method }
    }

    let currency: Currency
    let balance: Double
    let monthIncome: Double
    let monthExpense: Double
    let methods: [MethodBalance]

    var id: Currency { currency }
}

@MainActor
@Observable
final class DashboardViewModel {

    /// Para birimi kartları (kaydı olanlar; ana para birimi her zaman vardır).
    private(set) var assets: [CurrencyAsset] = []
    /// Kaydırılan kartlardan seçili olanı.
    var selectedCurrency: Currency?
    /// Birden çok para birimi varken tümünün ana para birimindeki yaklaşık karşılığı.
    private(set) var convertedTotal: Double?
    private(set) var recentTransactions: [FinanceTransaction] = []
    /// Bu ayın bütçe durumu.
    private(set) var budgetProgress: [BudgetProgress] = []

    @ObservationIgnored private let session: AppSession
    @ObservationIgnored private var converter: CurrencyConverter
    @ObservationIgnored private var allItems: [FinanceTransaction] = []

    init(session: AppSession, converter: CurrencyConverter) {
        self.session = session
        self.converter = converter
    }

    var greeting: String {
        var hour = Calendar.turkish.component(.hour, from: .now)
        #if DEBUG
        // Ekran görüntülerinde durum çubuğu 09:41 gösterir.
        if ScreenshotSeeder.isRequested { hour = 9 }
        #endif
        switch hour {
        case 5..<12: return L10n.text("Günaydın")
        case 12..<18: return L10n.text("İyi günler")
        default: return L10n.text("İyi akşamlar")
        }
    }

    var selectedAsset: CurrencyAsset? {
        assets.first { $0.currency == selectedCurrency } ?? assets.first
    }

    func updateConverter(_ converter: CurrencyConverter) {
        self.converter = converter
    }

    func load() {
        allItems = session.fetchTransactions(TransactionFilter())
        let month = PeriodRange.make(period: .month, offset: 0)

        let used = Set(allItems.map(\.currency)).union([converter.mainCurrency])
        assets = Currency.allCases.filter(used.contains).map { currency in
            let items = allItems.filter { $0.currency == currency }
            let monthItems = items.filter { month.contains($0.date) }
            let methods = PaymentMethod.allCases.compactMap { method -> CurrencyAsset.MethodBalance? in
                let byMethod = items.filter { $0.paymentMethod == method }
                guard !byMethod.isEmpty else { return nil }
                return .init(method: method, balance: byMethod.reduce(0) { $0 + $1.signedAmount })
            }
            return CurrencyAsset(
                currency: currency,
                balance: items.reduce(0) { $0 + $1.signedAmount },
                monthIncome: monthItems.filter { $0.type == .income }.reduce(0) { $0 + $1.amount },
                monthExpense: monthItems.filter { $0.type == .expense }.reduce(0) { $0 + $1.amount },
                methods: methods
            )
        }
        // Ana para birimi önce, sonra hareketi olanlar sabit sırada.
        assets.sort { lhs, rhs in
            if (lhs.currency == converter.mainCurrency) != (rhs.currency == converter.mainCurrency) {
                return lhs.currency == converter.mainCurrency
            }
            return Currency.allCases.firstIndex(of: lhs.currency)! < Currency.allCases.firstIndex(of: rhs.currency)!
        }
        if selectedCurrency == nil || !assets.contains(where: { $0.currency == selectedCurrency }) {
            selectedCurrency = assets.first?.currency
        }

        convertedTotal = assets.count > 1
            ? assets.reduce(0) { $0 + converter.convertForReporting($1.balance, from: $1.currency).value }
            : nil

        if let scope = session.activeScope {
            budgetProgress = session.budgetProgress(in: scope, converter: converter)
        }
        refreshRecent()
    }

    /// Son hareketler seçili para biriminde gösterilir.
    func refreshRecent() {
        let currency = selectedAsset?.currency
        recentTransactions = Array(allItems.filter { $0.currency == currency }.prefix(5))
    }

    var mainCurrency: Currency { converter.mainCurrency }

    func category(for transaction: FinanceTransaction) -> Category? {
        session.category(id: transaction.categoryID)
    }
}
