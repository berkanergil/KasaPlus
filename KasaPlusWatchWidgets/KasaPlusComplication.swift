import SwiftUI
import WidgetKit

@main
struct KasaPlusWidgets: WidgetBundle {
    var body: some Widget {
        KasaPlusComplication()
    }
}

/// Kadran komplikasyonu: bu ayın neti ve sıradaki planlı ödeme.
struct KasaPlusComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "KasaPlusComplication", provider: ComplicationProvider()) { entry in
            ComplicationView(entry: entry)
                .containerBackground(for: .widget) { Color.clear }
        }
        .configurationDisplayName("Kasa+")
        .description("Bu ayın neti ve sıradaki ödeme.")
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
            income: 12_500,
            expense: 8_300,
            upcoming: [],
            recent: [],
            categories: []
        ))
    )
}

struct ComplicationProvider: TimelineProvider {

    func placeholder(in context: Context) -> ComplicationEntry { .placeholder }

    func getSnapshot(in context: Context, completion: @escaping (ComplicationEntry) -> Void) {
        completion(context.isPreview ? .placeholder : currentEntry(at: .now))
    }

    /// Tutar yalnızca yeni veriyle değişir; "3 gün" gibi geri sayım ise her gün
    /// ilerlemeli. Bu yüzden önümüzdeki gece yarıları için birer giriş üretilir.
    func getTimeline(in context: Context, completion: @escaping (Timeline<ComplicationEntry>) -> Void) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        var entries = [currentEntry(at: .now)]
        for offset in 1...3 {
            if let midnight = calendar.date(byAdding: .day, value: offset, to: today) {
                entries.append(currentEntry(at: midnight))
            }
        }
        completion(Timeline(entries: entries, policy: .atEnd))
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

    // Küçük daire: "NET" etiketi ve kısa, büyük tutar.
    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: -1) {
                Text("NET")
                    .font(.system(size: 9, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                netText(compact: true)
                    .font(.system(size: 17, weight: .bold, design: .rounded))
            }
            .padding(3)
        }
    }

    // Dikdörtgen: dönem, büyük net tutar ve sıradaki ödeme.
    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(periodLabel)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)

            if let content = entry.content {
                // Yaklaşan ödeme yoksa satır gösterilmez; tutar alanın tamamını kullanır.
                netText(compact: false)
                    .font(.system(size: content.nextPayment == nil ? 34 : 28, weight: .bold, design: .rounded))
                    .frame(maxHeight: .infinity, alignment: .leading)

                if let payment = content.nextPayment {
                    Text("\(payment.title) · \(DueLabel.text(for: payment.dueDate, now: entry.date))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            } else {
                Text("iPhone'da Kasa+'yı açın")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // Köşe: alan dar; tutar simgesiz ve büyük, para birimi kavisteki etikette.
    private var corner: some View {
        netText(compact: true, includesSymbol: false)
            .font(.system(size: 22, weight: .bold, design: .rounded))
            .widgetLabel {
                Text("NET \(CompactAmount.symbol(for: entry.content?.currencyCode ?? "TRY"))")
            }
    }

    // Satır içi: "Net +₺75".
    private var inline: some View {
        if let content = entry.content {
            Text("Net \(WatchFormat.money(content.net, code: content.currencyCode, showsSign: true))")
        } else {
            Text("Kasa+")
        }
    }

    // MARK: - Net tutar

    /// İşaretli net tutar. Tam renkli kadranda artı yeşil, eksi kırmızı.
    /// Kadranın kendi rengine boyadığı (accented) kadranlarda renk seçilemez:
    /// eksi kadranın vurgu rengine, artı beyaza düşer — ikisi yine ayırt edilir.
    private func netText(compact: Bool, includesSymbol: Bool = true) -> some View {
        let text: String
        if let content = entry.content {
            text = compact
                ? CompactAmount.text(content.net, code: content.currencyCode, includesSymbol: includesSymbol)
                : WatchFormat.money(content.net, code: content.currencyCode, showsSign: true)
        } else {
            text = "—"
        }
        return Text(text)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .foregroundStyle(renderingMode == .fullColor ? netColor : .primary)
            .widgetAccentable(isNegative)
    }

    private var isNegative: Bool { (entry.content?.net ?? 0) < 0 }

    private var netColor: Color {
        guard let net = entry.content?.net else { return .primary }
        return net >= 0 ? WatchTheme.income : WatchTheme.expense
    }

    private var periodLabel: String {
        guard let title = entry.content?.periodTitle, !title.isEmpty else { return "Kasa+" }
        return String(localized: "Net · \(title)")
    }
}

/// Daire ve köşe için "+1,2B₺" gibi işaretli kısa tutar.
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

/// "Bugün", "Yarın", "3 gün", "2 gün gecikti".
enum DueLabel {
    static func text(for due: Date, now: Date) -> String {
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: due)).day ?? 0
        switch days {
        case ..<0: return String(localized: "\(-days) gün gecikti")
        case 0: return String(localized: "Bugün")
        case 1: return String(localized: "Yarın")
        default: return String(localized: "\(days) gün sonra")
        }
    }
}
