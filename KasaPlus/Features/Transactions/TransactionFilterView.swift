import SwiftUI

/// Tür, ödeme yöntemi, banka ve kategori filtreleri (PRD 5.3).
///
/// Ayrı bir sayfa yerine yerinde açılan menüdür; seçimler anında uygulanır ve
/// menü birden çok seçim için açık kalır.
struct TransactionFilterMenu: View {

    @Bindable var viewModel: TransactionListViewModel

    @Environment(AppSession.self) private var session

    var body: some View {
        Menu {
            Section("Tür") {
                ForEach(TransactionType.allCases) { type in
                    Toggle(isOn: binding(for: type)) {
                        Label(type.title, systemImage: type.systemImage)
                    }
                }
            }

            Menu {
                ForEach(PaymentMethod.allCases) { method in
                    Toggle(isOn: binding(for: method)) {
                        Label(method.title, systemImage: method.systemImage)
                    }
                }
            } label: {
                Label(submenuTitle(L10n.text("Ödeme Yöntemi"), count: viewModel.filter.paymentMethods.count), systemImage: "creditcard")
            }

            Menu {
                if session.banks.isEmpty {
                    Text("Kayıtlı banka yok.")
                }
                ForEach(session.banks) { bank in
                    Toggle(bank.name, isOn: bankBinding(for: bank.id))
                }
            } label: {
                Label(submenuTitle(L10n.text("Bankalar"), count: viewModel.filter.bankIDs.count), systemImage: "building.columns")
            }

            Menu {
                if session.categories.isEmpty {
                    Text("Kategori bulunamadı.")
                }
                ForEach(TransactionType.allCases) { type in
                    Section(type == .income ? L10n.text("Gelir kategorileri") : L10n.text("Gider kategorileri")) {
                        ForEach(session.categories(for: type)) { category in
                            Toggle(isOn: binding(for: category.id)) {
                                Label {
                                    Text(category.name)
                                } icon: {
                                    CategoryMenuIcon(iconName: category.iconName, colorHex: category.colorHex)
                                }
                            }
                        }
                    }
                }
            } label: {
                Label(submenuTitle(L10n.text("Kategoriler"), count: viewModel.filter.categoryIDs.count), systemImage: "square.grid.2x2")
            }

            if viewModel.filter.isActive {
                Section {
                    Button("Tüm filtreleri temizle", role: .destructive) {
                        viewModel.resetFilter()
                    }
                }
            }
        } label: {
            Image(systemName: viewModel.filter.isActive
                  ? "line.3.horizontal.decrease.circle.fill"
                  : "line.3.horizontal.decrease.circle")
        }
        .menuActionDismissBehavior(.disabled)
        .accessibilityLabel("Filtrele")
    }

    private func submenuTitle(_ title: String, count: Int) -> String {
        count == 0 ? title : "\(title) (\(count))"
    }

    // MARK: - Binding yardımcıları

    private func binding(for type: TransactionType) -> Binding<Bool> {
        Binding(
            get: { viewModel.filter.types.contains(type) },
            set: { isOn in
                if isOn { viewModel.filter.types.insert(type) } else { viewModel.filter.types.remove(type) }
            }
        )
    }

    private func binding(for method: PaymentMethod) -> Binding<Bool> {
        Binding(
            get: { viewModel.filter.paymentMethods.contains(method) },
            set: { isOn in
                if isOn { viewModel.filter.paymentMethods.insert(method) } else { viewModel.filter.paymentMethods.remove(method) }
            }
        )
    }

    private func bankBinding(for bankID: UUID) -> Binding<Bool> {
        Binding(
            get: { viewModel.filter.bankIDs.contains(bankID) },
            set: { isOn in
                if isOn { viewModel.filter.bankIDs.insert(bankID) } else { viewModel.filter.bankIDs.remove(bankID) }
            }
        )
    }

    private func binding(for categoryID: UUID) -> Binding<Bool> {
        Binding(
            get: { viewModel.filter.categoryIDs.contains(categoryID) },
            set: { isOn in
                if isOn { viewModel.filter.categoryIDs.insert(categoryID) } else { viewModel.filter.categoryIDs.remove(categoryID) }
            }
        )
    }
}
