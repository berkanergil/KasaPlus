import Foundation
import Observation

@MainActor
@Observable
final class ReportsViewModel {

    var period: ReportPeriod = .month
    var periodOffset: Int = 0
    /// Kategori dağılımında hangi tür gösterilsin?
    var breakdownType: TransactionType = .expense
    var filter = TransactionFilter()

    private(set) var summary = PeriodSummary()
    private(set) var breakdown: [CategoryBreakdownItem] = []
    private(set) var comparison: PeriodComparison?
    /// Seçili dönemin kayıtları (dışa aktarma için).
    private(set) var items: [FinanceTransaction] = []

    @ObservationIgnored private let session: AppSession
    @ObservationIgnored private var converter: CurrencyConverter

    init(session: AppSession, converter: CurrencyConverter) {
        self.session = session
        self.converter = converter
    }

    var range: PeriodRange { PeriodRange.make(period: period, offset: periodOffset) }

    var comparisonLabel: String {
        switch period {
        case .today: return L10n.text("Dün")
        case .week: return L10n.text("Geçen hafta")
        case .month: return L10n.text("Geçen ay")
        case .year: return L10n.text("Geçen yıl")
        }
    }

    func updateConverter(_ converter: CurrencyConverter) {
        self.converter = converter
    }

    func load() {
        let builder = ReportBuilder(converter: converter)
        let currentRange = range

        var currentFilter = filter
        currentFilter.dateRange = currentRange.start ... currentRange.end
        let items = session.fetchTransactions(currentFilter)
        self.items = items

        summary = builder.summary(for: items)
        breakdown = builder.breakdown(
            for: items,
            type: breakdownType,
            categoryLookup: { [session] in session.category(id: $0) }
        )

        let previousRange = PeriodRange.make(period: period, offset: periodOffset - 1)
        var previousFilter = filter
        previousFilter.dateRange = previousRange.start ... previousRange.end
        let previousItems = session.fetchTransactions(previousFilter)

        comparison = PeriodComparison(
            current: summary,
            previous: builder.summary(for: previousItems),
            currentTitle: currentRange.title,
            previousTitle: previousRange.title
        )
    }

    func resetFilter() {
        filter.reset()
        load()
    }

    var breakdownTotal: Double {
        breakdown.reduce(0) { $0 + $1.total }
    }

    var hasData: Bool { !summary.isEmpty }

    enum ExportFormat { case csv, pdf }

    /// Dönemin kayıtlarını CSV ya da PDF dosyasına yazar.
    func export(_ format: ExportFormat) -> URL? {
        let builder = ReportBuilder(converter: converter)
        let content = ReportExporter.Content(
            profileName: session.activeProfile?.name,
            range: range,
            currency: converter.mainCurrency,
            summary: summary,
            expenseBreakdown: builder.breakdown(
                for: items,
                type: .expense,
                categoryLookup: { [session] in session.category(id: $0) }
            ),
            transactions: items,
            categoryName: { [session] in session.categoryName(id: $0) }
        )
        switch format {
        case .csv: return try? ReportExporter.csv(content)
        case .pdf: return try? ReportExporter.pdf(content)
        }
    }
}
