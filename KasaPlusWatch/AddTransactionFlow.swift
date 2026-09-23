import SwiftUI
import WatchKit

/// Hızlı ekleme: tutar → kategori. Kategori seçilince kayıt gönderilir.
struct AddTransactionFlow: View {

    @Environment(WatchStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let isIncome: Bool
    let currencyCode: String

    @State private var input = ""
    @State private var showsCategories = false

    private var amount: Double? {
        Double(input.replacingOccurrences(of: ",", with: "."))
    }

    var body: some View {
        NavigationStack {
            AmountPad(input: $input, tint: tint)
                .navigationTitle(amountTitle)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            showsCategories = true
                        } label: {
                            Image(systemName: "arrow.right")
                        }
                        .tint(tint)
                        .disabled((amount ?? 0) <= 0)
                        .accessibilityLabel("İleri")
                    }
                }
                .navigationDestination(isPresented: $showsCategories) {
                    CategoryChoiceList(categories: store.categories(isIncome: isIncome)) { category in
                        guard let amount, amount > 0 else { return }
                        store.addTransaction(isIncome: isIncome, amount: amount, category: category)
                        WKInterfaceDevice.current().play(.success)
                        dismiss()
                    }
                }
        }
    }

    /// Başlıkta girilen tutar gösterilir; boşken işlem türü.
    private var amountTitle: String {
        guard !input.isEmpty else {
            return String(localized: isIncome ? "Gelir" : "Gider")
        }
        let separator = Locale.current.decimalSeparator ?? ","
        return "\(input.replacingOccurrences(of: ",", with: separator)) \(currencySymbol)"
    }

    private var currencySymbol: String {
        switch currencyCode {
        case "TRY": return "₺"
        case "USD": return "$"
        case "EUR": return "€"
        case "GBP": return "£"
        default: return currencyCode
        }
    }

    private var tint: Color { isIncome ? WatchTheme.income : WatchTheme.expense }
}

/// Tutar girişi için sayı tuş takımı.
private struct AmountPad: View {
    @Binding var input: String
    let tint: Color

    private let rows: [[Key]] = [
        [.digit("1"), .digit("2"), .digit("3")],
        [.digit("4"), .digit("5"), .digit("6")],
        [.digit("7"), .digit("8"), .digit("9")],
        [.decimal, .digit("0"), .delete],
    ]

    enum Key: Hashable {
        case digit(String), decimal, delete
    }

    var body: some View {
        Grid(horizontalSpacing: 4, verticalSpacing: 4) {
            ForEach(rows, id: \.self) { row in
                GridRow {
                    ForEach(row, id: \.self) { key in
                        keyButton(key)
                    }
                }
            }
        }
    }

    private func keyButton(_ key: Key) -> some View {
        Button {
            press(key)
        } label: {
            Group {
                switch key {
                case .digit(let value): Text(value)
                case .decimal: Text(Locale.current.decimalSeparator ?? ",")
                case .delete: Image(systemName: "delete.left")
                }
            }
            .font(.system(.title3, design: .rounded).weight(.medium))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .buttonStyle(KeyButtonStyle(tint: tint))
        .accessibilityLabel(accessibilityLabel(for: key))
    }

    private func press(_ key: Key) {
        switch key {
        case .digit(let value):
            // Kuruş hanesi en fazla 2, toplam uzunluk makul düzeyde
            if let separator = input.firstIndex(of: ","), input.distance(from: separator, to: input.endIndex) > 2 { return }
            guard input.count < 9 else { return }
            if input == "0" { input = value } else { input += value }
        case .decimal:
            guard !input.contains(",") else { return }
            input = input.isEmpty ? "0," : input + ","
        case .delete:
            if !input.isEmpty { input.removeLast() }
        }
    }

    private func accessibilityLabel(for key: Key) -> Text {
        switch key {
        case .digit(let value): return Text(value)
        case .decimal: return Text("Ondalık ayırıcı")
        case .delete: return Text("Sil")
        }
    }
}

/// Tuş görünümü. Standart watchOS butonlarının asgari yüksekliği dört satırın
/// küçük saat ekranlarına sığmasını engellediği için tuşlar kendi stilini kullanır.
private struct KeyButtonStyle: ButtonStyle {
    let tint: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(tint)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.white.opacity(configuration.isPressed ? 0.28 : 0.14))
            )
            .contentShape(Rectangle())
    }
}

/// Kategori seçimi; seçim kaydı tamamlar.
private struct CategoryChoiceList: View {
    let categories: [WatchCategory]
    let onSelect: (WatchCategory) -> Void

    var body: some View {
        List(categories) { category in
            Button {
                onSelect(category)
            } label: {
                HStack(spacing: 10) {
                    WatchCategoryIcon(iconName: category.iconName, colorHex: category.colorHex)
                    Text(category.name)
                        .lineLimit(2)
                }
            }
        }
        .overlay {
            if categories.isEmpty {
                Text("iPhone'da kategori ekleyin.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .navigationTitle("Kategori")
    }
}
