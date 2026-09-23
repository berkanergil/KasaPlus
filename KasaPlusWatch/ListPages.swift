import SwiftUI
import WatchKit

/// İkinci sayfa: önümüzdeki 30 gündeki planlı ödemeler. Dokununca "Ödedim".
struct UpcomingPage: View {

    @Environment(WatchStore.self) private var store
    let payments: [WatchPlannedPayment]

    @State private var confirming: WatchPlannedPayment?

    var body: some View {
        List {
            if payments.isEmpty {
                EmptyRow(systemImage: "checkmark.circle", text: "Yaklaşan ödeme yok")
            }
            ForEach(payments) { payment in
                Button {
                    confirming = payment
                } label: {
                    HStack(spacing: 8) {
                        WatchCategoryIcon(iconName: payment.iconName, colorHex: payment.colorHex)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(payment.title)
                                .font(.footnote.weight(.medium))
                                .lineLimit(1)
                            Text(WatchFormat.money(payment.amount, code: payment.currencyCode))
                                .font(.caption2.weight(.semibold))
                            DueText(date: payment.dueDate)
                        }
                    }
                }
            }
        }
        .navigationTitle("Yaklaşan")
        .confirmationDialog(
            confirming?.title ?? "",
            isPresented: Binding(
                get: { confirming != nil },
                set: { if !$0 { confirming = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Ödedim, gidere ekle") {
                if let confirming {
                    store.markPaid(confirming)
                    WKInterfaceDevice.current().play(.success)
                }
                confirming = nil
            }
            Button("Vazgeç", role: .cancel) { confirming = nil }
        }
    }
}

/// Üçüncü sayfa: bu ayın son işlemleri.
struct RecentPage: View {
    let transactions: [WatchTransaction]

    var body: some View {
        List {
            if transactions.isEmpty {
                EmptyRow(systemImage: "tray", text: "Bu ay kayıt yok")
            }
            ForEach(transactions) { item in
                HStack(spacing: 8) {
                    WatchCategoryIcon(iconName: item.iconName, colorHex: item.colorHex)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title)
                            .font(.footnote.weight(.medium))
                            .lineLimit(1)
                        Text(item.date, format: .dateTime.day().month(.abbreviated))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    Text(WatchFormat.money(item.isIncome ? item.amount : -item.amount, code: item.currencyCode, showsSign: true))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(item.isIncome ? WatchTheme.income : WatchTheme.expense)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
            }
        }
        .navigationTitle("Son İşlemler")
    }
}

private struct DueText: View {
    let date: Date

    var body: some View {
        let days = Calendar.current.dateComponents(
            [.day],
            from: Calendar.current.startOfDay(for: .now),
            to: Calendar.current.startOfDay(for: date)
        ).day ?? 0

        Group {
            if days < 0 {
                Text("\(-days) gün gecikti").foregroundStyle(WatchTheme.expense)
            } else if days == 0 {
                Text("Bugün").foregroundStyle(.orange)
            } else if days == 1 {
                Text("Yarın").foregroundStyle(.secondary)
            } else {
                Text("\(days) gün sonra").foregroundStyle(.secondary)
            }
        }
        .font(.caption2)
    }
}

private struct EmptyRow: View {
    let systemImage: String
    let text: LocalizedStringKey

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.title3)
                .foregroundStyle(.secondary)
            Text(text)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .listRowBackground(Color.clear)
    }
}
