import SwiftUI

/// Etkin profilin aylık bütçeleri: ekleme, düzenleme, silme.
struct BudgetManagementView: View {

    @Environment(AppSession.self) private var session
    @Environment(AppSettings.self) private var settings
    @Environment(ExchangeRateService.self) private var exchangeRates
    @Environment(\.dismiss) private var dismiss

    @State private var editorRequest: BudgetEditorRequest?

    var body: some View {
        NavigationStack {
            List {
                let progress = session.budgetProgress(in: scope, converter: converter)
                Section {
                    if progress.isEmpty {
                        Text("Henüz bütçe yok. Tüm giderler ya da bir kategori için aylık limit belirleyin.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(progress) { item in
                        Button {
                            editorRequest = BudgetEditorRequest(
                                draft: BudgetDraft(id: item.id, categoryID: item.categoryID, amount: item.limit)
                            )
                        } label: {
                            BudgetProgressRow(progress: item, currency: settings.mainCurrency)
                        }
                        .tint(.primary)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) {
                                session.deleteBudget(id: item.id)
                            } label: {
                                Label("Sil", systemImage: "trash")
                            }
                            .tint(AppTheme.expense)
                        }
                    }
                } footer: {
                    Text(footer)
                }
            }
            .navigationTitle("Bütçeler")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Kapat") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        editorRequest = BudgetEditorRequest(draft: BudgetDraft())
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Yeni bütçe")
                }
            }
            .sheet(item: $editorRequest) { request in
                BudgetEditorView(draft: request.draft)
            }
        }
    }

    private var scope: ProfileScope {
        session.activeScope ?? ProfileScope(profileID: Profile.defaultProfileID, includesUnassigned: true)
    }

    private var converter: CurrencyConverter {
        CurrencyConverter(snapshot: exchangeRates.snapshot, mainCurrency: settings.mainCurrency)
    }

    private var footer: String {
        let base = L10n.text("Bütçeler aylıktır; %80'e ulaşınca ve aşılınca bildirim gelir.")
        guard let profile = session.profileLabel(id: session.activeProfileID) else { return base }
        return L10n.format("%@ profili için.", profile) + " " + base
    }
}

/// `sheet(item:)` için kimlikli kap.
struct BudgetEditorRequest: Identifiable {
    let id = UUID()
    var draft: BudgetDraft
}

// MARK: - Düzenleyici

struct BudgetEditorView: View {

    @Environment(AppSession.self) private var session
    @Environment(AppSettings.self) private var settings
    @Environment(ExchangeRateService.self) private var exchangeRates
    @Environment(\.dismiss) private var dismiss

    @State var draft: BudgetDraft
    @FocusState private var isAmountFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section("Kapsam") {
                    Picker(selection: $draft.categoryID) {
                        Label("Tüm giderler", systemImage: "chart.pie").tag(UUID?.none)
                        ForEach(session.categories(for: .expense)) { category in
                            Label {
                                Text(category.name)
                            } icon: {
                                CategoryMenuIcon(iconName: category.iconName, colorHex: category.colorHex)
                            }
                            .tag(UUID?.some(category.id))
                        }
                    } label: {
                        Text("Kategori")
                    }
                    .pickerStyle(.menu)
                }

                Section {
                    AmountField(
                        amount: $draft.amount,
                        tint: AppTheme.expense,
                        fontSize: 30,
                        currency: settings.mainCurrency,
                        focus: $isAmountFocused
                    )
                } header: {
                    Text("Aylık limit")
                } footer: {
                    Text(L10n.format("Tutar %@ cinsindendir.", settings.mainCurrency.displayName))
                }
            }
            .navigationTitle(draft.id == nil ? L10n.text("Yeni Bütçe") : L10n.text("Bütçeyi Düzenle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Vazgeç") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") { save() }
                        .fontWeight(.semibold)
                        .disabled(!draft.isValid)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Bitti") { isAmountFocused = false }
                        .fontWeight(.semibold)
                }
            }
            .task { if draft.id == nil { isAmountFocused = true } }
        }
        .presentationDetents([.medium])
    }

    private func save() {
        var draft = draft
        draft.currency = settings.mainCurrency
        guard session.saveBudget(draft) else { return }
        // Bütçe kurulduğu anda zaten aşılmışsa bildirim gönderme; mevcut durumu kaydet.
        let rates = exchangeRates.snapshot
        let fallback = settings.defaultMainCurrency
        BudgetAlertService.evaluate(session: session, converter: { currency in
            CurrencyConverter(snapshot: rates, mainCurrency: currency ?? fallback)
        }, notify: false)
        dismiss()
    }
}

// MARK: - Satır (yönetim ekranı ve Özet kartında ortak)

struct BudgetProgressRow: View {

    @Environment(AppSession.self) private var session
    let progress: BudgetProgress
    let currency: Currency

    var body: some View {
        let category = progress.categoryID.flatMap { session.category(id: $0) }
        HStack(spacing: 12) {
            CategoryIconBadge(
                iconName: category?.iconName ?? "chart.pie.fill",
                colorHex: category?.colorHex ?? "#3E63DD",
                size: 32
            )
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(category?.name ?? (progress.categoryID == nil ? L10n.text("Tüm giderler") : L10n.text("Silinmiş kategori")))
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text("\(Formatters.money(progress.spent, currency: currency)) / \(Formatters.money(progress.limit, currency: currency))")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                ProgressView(value: min(progress.ratio, 1))
                    .tint(tint)
                Text(statusText)
                    .font(.caption2)
                    .foregroundStyle(progress.level == .normal ? Color.secondary : tint)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private var tint: Color {
        switch progress.level {
        case .normal: return AppTheme.income
        case .warning: return .orange
        case .exceeded: return AppTheme.expense
        }
    }

    private var statusText: String {
        progress.remaining >= 0
            ? L10n.format("%@ kaldı", Formatters.money(progress.remaining, currency: currency))
            : L10n.format("%@ aşıldı", Formatters.money(-progress.remaining, currency: currency))
    }
}
