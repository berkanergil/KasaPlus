import SwiftUI

/// İlk sayfa: etkin profilin bugünkü ya da bu ayki özeti ve hızlı ekleme.
struct SummaryPage: View {

    @Environment(WatchStore.self) private var store
    let snapshot: WatchSnapshot

    @State private var addType: AddType?
    /// Bugün / bu ay seçimi saatte kalıcıdır.
    @AppStorage("watch.summaryShowsToday") private var showsToday = false

    enum AddType: String, Identifiable {
        case income, expense
        var id: String { rawValue }
        var isIncome: Bool { self == .income }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if snapshot.profiles.count > 1 {
                    Picker("Profil", selection: Binding(
                        get: { snapshot.activeProfile?.id ?? UUID() },
                        set: { store.selectProfile(id: $0) }
                    )) {
                        ForEach(snapshot.profiles) { profile in
                            Text(profile.name).tag(profile.id)
                        }
                    }
                    .pickerStyle(.navigationLink)
                }

                HStack(spacing: 6) {
                    periodButton(title: "Bugün", isSelected: showsToday) { showsToday = true }
                    periodButton(title: "Bu ay", isSelected: !showsToday) { showsToday = false }
                }

                VStack(alignment: .leading, spacing: 2) {
                    Group {
                        if showsToday {
                            Text("Bugün")
                        } else {
                            Text(snapshot.periodTitle)
                        }
                    }
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text(WatchFormat.money(net, code: snapshot.activeCurrencyCode, showsSign: true))
                        .font(.system(.title2, design: .rounded).weight(.bold))
                        .foregroundStyle(net >= 0 ? WatchTheme.income : WatchTheme.expense)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .contentTransition(.numericText())
                }

                HStack {
                    totalRow(title: "Gelir", amount: income, tint: WatchTheme.income)
                    totalRow(title: "Gider", amount: expense, tint: WatchTheme.expense)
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

    private var income: Double {
        let profile = snapshot.activeProfile
        return (showsToday ? profile?.todayIncome : profile?.income) ?? 0
    }

    private var expense: Double {
        let profile = snapshot.activeProfile
        return (showsToday ? profile?.todayExpense : profile?.expense) ?? 0
    }

    private var net: Double { income - expense }

    private func periodButton(title: LocalizedStringKey, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption2.weight(.semibold))
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
                .background(
                    Capsule().fill(isSelected ? WatchTheme.accent.opacity(0.35) : Color.white.opacity(0.1))
                )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
    }

    private func totalRow(title: LocalizedStringKey, amount: Double, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(WatchFormat.money(amount, code: snapshot.activeCurrencyCode))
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
