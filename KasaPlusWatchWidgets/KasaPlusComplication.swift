import SwiftUI
import WidgetKit

@main
struct KasaPlusWidgets: WidgetBundle {
    var body: some Widget {
        KasaPlusComplication()
    }
}

/// Kadran komplikasyonu ve Akıllı Yığın widget'ı: etkin profilin bu ayki işaretli net bakiyesi.
struct KasaPlusComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "KasaPlusComplication", provider: ComplicationProvider()) { entry in
            ComplicationView(entry: entry)
                .containerBackground(for: .widget) { Color.clear }
        }
        .configurationDisplayName("Kasa+")
        .description("Bu ayın net bakiyesi.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
    }
}

// MARK: - Zaman çizelgesi

struct ComplicationEntry: TimelineEntry {
    let date: Date
    /// nil: Watch henüz iPhone'dan veri almadı ya da oturum kapalı.
    let content: ComplicationContent?

    static let placeholder = ComplicationEntry(
        date: .now,
        content: ComplicationContent(WatchSnapshot(
            isSignedIn: true,
            generatedAt: .now,
            currencyCode: "TRY",
            entryCurrencyCode: "TRY",
            periodTitle: "",
            activeProfileID: nil,
            profiles: [WatchProfile(
                id: UUID(),
                name: "",
                income: 12_500,
                expense: 8_300,
                todayIncome: 0,
                todayExpense: 0,
                upcoming: [],
                recent: []
            )],
            categories: []
        ))
    )
}

struct ComplicationProvider: TimelineProvider {

    func placeholder(in context: Context) -> ComplicationEntry { .placeholder }

    func getSnapshot(in context: Context, completion: @escaping (ComplicationEntry) -> Void) {
        completion(context.isPreview ? .placeholder : currentEntry(at: .now))
    }

    /// Bakiye yalnızca yeni veriyle değişir; Watch uygulaması veri gelince yeniler.
    /// Ay dönünce bakiye sıfırlandığı için ayın ilk gününde de yenilenir.
    func getTimeline(in context: Context, completion: @escaping (Timeline<ComplicationEntry>) -> Void) {
        let calendar = Calendar.current
        let nextMonth = calendar.dateInterval(of: .month, for: .now)?.end ?? .now.addingTimeInterval(86_400)
        completion(Timeline(entries: [currentEntry(at: .now)], policy: .after(nextMonth)))
    }

    private func currentEntry(at date: Date) -> ComplicationEntry {
        guard let snapshot = SharedSnapshotStore.load(), snapshot.isSignedIn else {
            return ComplicationEntry(date: date, content: nil)
        }
        return ComplicationEntry(date: date, content: ComplicationContent(snapshot))
    }
}

// MARK: - Görünümler

struct ComplicationView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: ComplicationEntry

    var body: some View {
        switch family {
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular
        case .accessoryCorner: corner
        default: inline
        }
    }

    // Tüm görünümlerde işaretli net bakiye yazar: "+50", "−250". Yer olan
    // görünümlerde (dikdörtgen, satır içi) yanında ana para biriminin simgesi durur.

    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            balanceText(compact: true)
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .padding(4)
        }
    }

    // Dikdörtgen (Akıllı Yığın): büyük bakiye ve yanında küçük, soluk para birimi simgesi.
    private var rectangular: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            balanceText(compact: false)
                .font(.system(size: 44, weight: .bold, design: .rounded))
            if let symbol {
                Text(symbol)
                    .font(.system(size: 24, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var corner: some View {
        balanceText(compact: true)
            .font(.system(size: 22, weight: .bold, design: .rounded))
    }

    private var inline: some View {
        Text([balanceString(compact: false), symbol].compactMap { $0 }.joined(separator: " "))
    }

    /// Ana para biriminin simgesi (₺, $, €, £); veri yoksa gösterilmez.
    private var symbol: String? {
        guard let code = entry.content?.currencyCode else { return nil }
        let value = CompactAmount.symbol(for: code)
        return value.isEmpty ? code : value
    }

    // MARK: - Bakiye

    /// İşaretli bakiye, para birimi simgesi olmadan. Tam renkli kadranda artı yeşil,
    /// eksi kırmızı. Kadranın kendi rengine boyadığı (accented) kadranlarda renk
    /// seçilemez: eksi kadranın vurgu rengine, artı beyaza düşer.
    private func balanceText(compact: Bool) -> some View {
        Text(balanceString(compact: compact))
            .lineLimit(1)
            .minimumScaleFactor(0.4)
            .foregroundStyle(renderingMode == .fullColor ? netColor : .primary)
            .widgetAccentable(isNegative)
    }

    private func balanceString(compact: Bool) -> String {
        guard let net = entry.content?.net else { return "—" }
        return compact
            ? CompactAmount.text(net, code: "", includesSymbol: false)
            : BalanceFormat.signed(net)
    }

    private var isNegative: Bool { (entry.content?.net ?? 0) < 0 }

    private var netColor: Color {
        guard let net = entry.content?.net else { return .primary }
        return net >= 0 ? WatchTheme.income : WatchTheme.expense
    }
}

/// Tam bakiye: "+50", "−1.250", "+12,5". Para birimi simgesi yok.
enum BalanceFormat {
    static func signed(_ value: Double) -> String {
        let sign = value > 0 ? "+" : (value < 0 ? "−" : "")
        return sign + abs(value).formatted(.number.precision(.fractionLength(0...2)))
    }
}

/// Daire ve köşe için "+1,2B" gibi işaretli kısa tutar.
enum CompactAmount {
    static func text(_ value: Double, code: String, includesSymbol: Bool = true) -> String {
        let sign = value > 0 ? "+" : (value < 0 ? "−" : "")
        let magnitude = abs(value)
        let number: String
        switch magnitude {
        case 1_000_000...:
            number = (magnitude / 1_000_000).formatted(.number.precision(.fractionLength(0...1))) + String(localized: "M")
        case 10_000...:
            number = (magnitude / 1_000).formatted(.number.precision(.fractionLength(0))) + String(localized: "B")
        case 1_000...:
            number = (magnitude / 1_000).formatted(.number.precision(.fractionLength(0...1))) + String(localized: "B")
        default:
            number = magnitude.formatted(.number.precision(.fractionLength(0)))
        }
        return sign + number + (includesSymbol ? symbol(for: code) : "")
    }

    static func symbol(for code: String) -> String {
        switch code {
        case "TRY": return "₺"
        case "USD": return "$"
        case "EUR": return "€"
        case "GBP": return "£"
        default: return ""
        }
    }
}
