import SwiftUI

/// İşlem filtreleri: tür, para birimi, ödeme yöntemi ve kategori için yan yana
/// açılır menülü çipler (PRD 5.3). Seçimler anında uygulanır; menü birden çok
/// seçim için açık kalır.
struct TransactionFilterChips: View {

    @Bindable var viewModel: TransactionListViewModel

    @Environment(AppSession.self) private var session

    var body: some View {
        FilterChip(
            title: chipTitle(L10n.text("Tür"), selected: viewModel.filter.types.map(\.title)),
            isActive: !viewModel.filter.types.isEmpty
        ) {
            ForEach(TransactionType.allCases) { type in
                Toggle(isOn: binding(\.types, type)) {
                    Label(type.title, systemImage: type.systemImage)
                }
            }
        }

        FilterChip(
            title: chipTitle(L10n.text("Para birimi"), selected: Currency.allCases.filter { viewModel.filter.currencies.contains($0) }.map(\.symbol)),
            isActive: !viewModel.filter.currencies.isEmpty
        ) {
            ForEach(Currency.allCases) { currency in
                Toggle("\(currency.symbol)  \(currency.title)", isOn: binding(\.currencies, currency))
            }
        }

        FilterChip(
            title: chipTitle(L10n.text("Yöntem"), selected: viewModel.filter.paymentMethods.map(\.shortTitle)),
            isActive: !viewModel.filter.paymentMethods.isEmpty
        ) {
            ForEach(PaymentMethod.allCases) { method in
                Toggle(isOn: binding(\.paymentMethods, method)) {
                    Label(method.title, systemImage: method.systemImage)
                }
            }
        }

        FilterChip(
            title: chipTitle(L10n.text("Kategori"), selected: session.categories.filter { viewModel.filter.categoryIDs.contains($0.id) }.map(\.name)),
            isActive: !viewModel.filter.categoryIDs.isEmpty
        ) {
            if session.categories.isEmpty {
                Text("Kategori bulunamadı.")
            }
            ForEach(TransactionType.allCases) { type in
                Section(type == .income ? L10n.text("Gelir kategorileri") : L10n.text("Gider kategorileri")) {
                    ForEach(session.categories(for: type)) { category in
                        Toggle(isOn: binding(\.categoryIDs, category.id)) {
                            Label {
                                Text(category.name)
                            } icon: {
                                CategoryMenuIcon(iconName: category.iconName, colorHex: category.colorHex)
                            }
                        }
                    }
                }
            }
        }

        if viewModel.filter.activeCriteriaCount > (viewModel.filter.searchText.isEmpty ? 0 : 1) {
            Button {
                withAnimation { viewModel.resetFilter() }
            } label: {
                FilterChipLabel(title: L10n.text("Temizle"), systemImage: "xmark")
            }
            .buttonStyle(.plain)
        }
    }

    /// "Para birimi" → tek seçimde "$", çok seçimde "Para birimi · 2".
    private func chipTitle(_ title: String, selected: [String]) -> String {
        switch selected.count {
        case 0: return title
        case 1: return selected[0]
        default: return "\(title) · \(selected.count)"
        }
    }

    private func binding<Value: Hashable>(_ keyPath: WritableKeyPath<TransactionFilter, Set<Value>>, _ value: Value) -> Binding<Bool> {
        Binding(
            get: { viewModel.filter[keyPath: keyPath].contains(value) },
            set: { isOn in
                if isOn { viewModel.filter[keyPath: keyPath].insert(value) } else { viewModel.filter[keyPath: keyPath].remove(value) }
            }
        )
    }
}
