import AppIntents
import SwiftUI
import WidgetKit

// iPhone ana ekran / kilit ekranı widget'ları ve Kontrol Merkezi düğmeleri.
// Veri, iPhone uygulamasının App Group'a yazdığı özetten (`WatchSnapshot`) okunur;
// "Gider ekle" düğmeleri uygulamayı yeni kayıt ekranıyla açar.

@main
struct KasaPlusWidgetBundle: WidgetBundle {
    var body: some Widget {
        BalanceWidget()
        if #available(iOS 18.0, *) {
            QuickAddExpenseControl()
            QuickAddIncomeControl()
        }
    }
}

// MARK: - Bakiye widget'ı

struct BalanceWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "KasaPlusBalance", provider: BalanceProvider()) { entry in
            BalanceWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Bakiye")
        .description("Bu ayın net bakiyesi ve bugünkü harcaman; tek dokunuşla gider ekle.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

struct BalanceEntry: TimelineEntry {
    let date: Date
    /// nil: uygulama henüz açılmadı ya da oturum kapalı.
    let summary: Summary?

    struct Summary {
        let profileName: String?
        let currencyCode: String
        let net: Double
        let todayExpense: Double
        let todayIncome: Double
    }

    static let placeholder = BalanceEntry(
        date: .now,
        summary: Summary(profileName: nil, currencyCode: "TRY", net: 25_600, todayExpense: 860, todayIncome: 0)
    )
}

struct BalanceProvider: TimelineProvider {

    func placeholder(in context: Context) -> BalanceEntry { .placeholder }

    func getSnapshot(in context: Context, completion: @escaping (BalanceEntry) -> Void) {
        completion(context.isPreview ? .placeholder : entry(at: .now))
    }

    /// Uygulama veri değiştikçe yeniler; gün dönünce "bugün" sıfırlansın diye
    /// gece yarısı da yenilenir.
    func getTimeline(in context: Context, completion: @escaping (Timeline<BalanceEntry>) -> Void) {
        let calendar = Calendar.current
        let midnight = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: .now) ?? .now)
        completion(Timeline(entries: [entry(at: .now), entry(at: midnight)], policy: .after(midnight)))
    }

    private func entry(at date: Date) -> BalanceEntry {
        guard let snapshot = SharedSnapshotStore.load(), snapshot.isSignedIn,
              let profile = snapshot.activeProfile
        else { return BalanceEntry(date: date, summary: nil) }

        let calendar = Calendar.current
        // Özet eski bir güne/aya aitse o dönemin toplamları artık geçerli değildir.
        let sameDay = calendar.isDate(snapshot.generatedAt, inSameDayAs: date)
        let sameMonth = calendar.isDate(snapshot.generatedAt, equalTo: date, toGranularity: .month)
        return BalanceEntry(
            date: date,
            summary: BalanceEntry.Summary(
                profileName: snapshot.profiles.count > 1 ? profile.name : nil,
                currencyCode: snapshot.activeCurrencyCode,
                net: sameMonth ? profile.net : 0,
                todayExpense: sameDay ? profile.todayExpense : 0,
                todayIncome: sameDay ? profile.todayIncome : 0
            )
        )
    }
}

struct BalanceWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: BalanceEntry

    var body: some View {
        if let summary = entry.summary {
            switch family {
            case .systemMedium: medium(summary)
            case .accessoryRectangular: rectangular(summary)
            case .accessoryCircular: circular(summary)
            case .accessoryInline: Text("Kasa+ \(WidgetMoney.signed(summary.net, code: summary.currencyCode))")
            default: small(summary)
            }
        } else {
            signedOut
        }
    }

    // MARK: Ana ekran

    private func small(_ summary: BalanceEntry.Summary) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            header(summary)
            Spacer(minLength: 0)
            balance(summary, size: 26)
            todayLine(summary)
            Button(intent: OpenQuickAddIntent(kind: .expense)) {
                Label("Gider ekle", systemImage: "minus")
                    .font(.caption.weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
            .tint(WidgetTheme.expense)
        }
    }

    private func medium(_ summary: BalanceEntry.Summary) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                header(summary)
                Spacer(minLength: 0)
                balance(summary, size: 30)
                todayLine(summary)
            }
            VStack(spacing: 8) {
                quickAddButton(.expense)
                quickAddButton(.income)
            }
            .frame(width: 128)
        }
    }

    private func quickAddButton(_ kind: QuickAddKind) -> some View {
        Button(intent: OpenQuickAddIntent(kind: kind)) {
            Label(kind == .expense ? "Gider ekle" : "Gelir ekle", systemImage: kind == .expense ? "minus" : "plus")
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .tint(kind == .expense ? WidgetTheme.expense : WidgetTheme.income)
    }

    private func header(_ summary: BalanceEntry.Summary) -> some View {
        HStack(spacing: 4) {
            Text("Bu ay")
            if let profile = summary.profileName {
                Text("· \(profile)").lineLimit(1)
            }
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)
    }

    private func balance(_ summary: BalanceEntry.Summary, size: CGFloat) -> some View {
        Text(WidgetMoney.signed(summary.net, code: summary.currencyCode))
            .font(.system(size: size, weight: .bold, design: .rounded))
            .foregroundStyle(summary.net >= 0 ? WidgetTheme.income : WidgetTheme.expense)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .contentTransition(.numericText())
    }

    private func todayLine(_ summary: BalanceEntry.Summary) -> some View {
        HStack(spacing: 4) {
            Text("Bugün")
            Text(WidgetMoney.signed(-summary.todayExpense, code: summary.currencyCode))
                .foregroundStyle(summary.todayExpense > 0 ? WidgetTheme.expense : .secondary)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    // MARK: Kilit ekranı

    private func rectangular(_ summary: BalanceEntry.Summary) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("Kasa+ · Bu ay")
                .font(.caption2.weight(.semibold))
                .widgetAccentable()
            Text(WidgetMoney.signed(summary.net, code: summary.currencyCode))
                .font(.system(.title3, design: .rounded).weight(.bold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            HStack(spacing: 3) {
                Text("Bugün")
                Text(WidgetMoney.signed(-summary.todayExpense, code: summary.currencyCode))
            }
            .font(.caption2)
            .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func circular(_ summary: BalanceEntry.Summary) -> some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                Text("Bugün")
                    .font(.system(size: 9, weight: .semibold))
                Text(WidgetMoney.compact(summary.todayExpense))
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
            }
            .padding(4)
        }
        .widgetURL(QuickAddRequestStore.url(for: .expense))
    }

    private var signedOut: some View {
        VStack(spacing: 4) {
            Image(systemName: "lock.fill")
            Text("Kasa+'yı açın")
                .font(.caption)
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(.secondary)
    }
}

// MARK: - Kontrol Merkezi / Eylem Düğmesi

@available(iOS 18.0, *)
struct QuickAddExpenseControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.berkanergil.kasaplus.add-expense") {
            ControlWidgetButton(action: OpenQuickAddIntent(kind: .expense)) {
                Label("Gider Ekle", systemImage: "minus.circle.fill")
            }
        }
        .displayName("Gider Ekle")
        .description("Kasa+'yı yeni gider ekranıyla açar.")
    }
}

@available(iOS 18.0, *)
struct QuickAddIncomeControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.berkanergil.kasaplus.add-income") {
            ControlWidgetButton(action: OpenQuickAddIntent(kind: .income)) {
                Label("Gelir Ekle", systemImage: "plus.circle.fill")
            }
        }
        .displayName("Gelir Ekle")
        .description("Kasa+'yı yeni gelir ekranıyla açar.")
    }
}

// MARK: - Biçimlendirme

enum WidgetTheme {
    static let income = Color(red: 0.12, green: 0.62, blue: 0.38)
    static let expense = Color(red: 0.88, green: 0.27, blue: 0.29)
}

enum WidgetMoney {
    /// "+₺25.600", "−₺860"
    static func signed(_ value: Double, code: String) -> String {
        let style = FloatingPointFormatStyle<Double>.Currency(code: code)
            .precision(.fractionLength(value.rounded() == value ? 0 : 2))
        let text = abs(value).formatted(style)
        if value > 0 { return "+" + text }
        if value < 0 { return "−" + text }
        return text
    }

    /// Daire için kısa tutar: "860", "4,8B", "1,2M"
    static func compact(_ value: Double) -> String {
        let magnitude = abs(value)
        switch magnitude {
        case 1_000_000...:
            return (magnitude / 1_000_000).formatted(.number.precision(.fractionLength(0...1))) + String(localized: "M")
        case 1_000...:
            return (magnitude / 1_000).formatted(.number.precision(.fractionLength(0...1))) + String(localized: "B")
        default:
            return magnitude.formatted(.number.precision(.fractionLength(0)))
        }
    }
}
