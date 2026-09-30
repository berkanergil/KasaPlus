import SwiftUI

/// İlk sayfa: bu ayın özeti ve hızlı ekleme.
struct SummaryPage: View {

    @Environment(WatchStore.self) private var store
    let snapshot: WatchSnapshot

    @State private var addType: AddType?

    enum AddType: String, Identifiable {
        case income, expense
        var id: String { rawValue }
        var isIncome: Bool { self == .income }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(snapshot.periodTitle)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text(WatchFormat.money(snapshot.net, code: snapshot.currencyCode, showsSign: true))
                        .font(.system(.title2, design: .rounded).weight(.bold))
                        .foregroundStyle(snapshot.net >= 0 ? WatchTheme.income : WatchTheme.expense)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .contentTransition(.numericText())
                }

                HStack {
                    totalRow(title: "Gelir", amount: snapshot.income, tint: WatchTheme.income)
                    totalRow(title: "Gider", amount: snapshot.expense, tint: WatchTheme.expense)
                }

                HStack(spacing: 8) {
                    addButton(.expense)
                    addButton(.income)
                }
                .padding(.top, 4)

                if store.queuedCount > 0 {
                    Label("\(store.queuedCount) işlem iPhone'a gönderilecek", systemImage: "arrow.triangle.2.circlepath")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle("Kasa+")
        .sheet(item: $addType) { type in
            AddTransactionFlow(isIncome: type.isIncome, currencyCode: snapshot.entryCurrencyCode)
        }
    }

    private func totalRow(title: LocalizedStringKey, amount: Double, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(WatchFormat.money(amount, code: snapshot.currencyCode))
                .font(.footnote.weight(.semibold))
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func addButton(_ type: AddType) -> some View {
        Button {
            addType = type
        } label: {
            Label {
                type.isIncome ? Text("Gelir") : Text("Gider")
            } icon: {
                Image(systemName: "plus")
            }
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
        }
        .tint(type.isIncome ? WatchTheme.income : WatchTheme.expense)
        .buttonStyle(.borderedProminent)
        .accessibilityLabel(type.isIncome ? Text("Gelir ekle") : Text("Gider ekle"))
    }
}
