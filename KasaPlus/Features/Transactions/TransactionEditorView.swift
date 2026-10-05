import SwiftUI
import TipKit
import UIKit

struct TransactionEditorView: View {

    enum Mode: Identifiable {
        case create(type: TransactionType)
        case edit(transaction: FinanceTransaction)

        var id: String {
            switch self {
            case .create(let type): return "create-\(type.rawValue)"
            case .edit(let transaction): return "edit-\(transaction.id.uuidString)"
            }
        }
    }

    /// Klavye odağının olabileceği alanlar (satır kimliğiyle).
    enum Field: Hashable {
        case amount(UUID)
        case note(UUID)
    }

    let mode: Mode

    @Environment(AppSession.self) private var session
    @Environment(AppSettings.self) private var settings
    @Environment(ExchangeRateService.self) private var exchangeRates
    @Environment(\.dismiss) private var dismiss

    @State private var viewModel: TransactionEditorViewModel?
    @FocusState private var focusedField: Field?
    /// Not alanındaki Return ile açılan satıra kaydırmak için.
    @State private var scrollProxy: ScrollViewProxy?

    var body: some View {
        NavigationStack {
            Group {
                if let viewModel {
                    form(viewModel)
                } else {
                    ProgressView()
                }
            }
            .navigationTitle(viewModel?.title ?? "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Vazgeç") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") {
                        if viewModel?.save() == true { dismiss() }
                    }
                    .fontWeight(.semibold)
                    .disabled(viewModel?.canSave != true)
                }
            }
        }
        .task {
            if viewModel == nil {
                let model = TransactionEditorViewModel(
                    session: session,
                    mode: mode,
                    defaultCurrency: settings.defaultEntryCurrency
                )
                for row in model.rows {
                    model.paymentMethodDidChange(rowID: row.id)
                }
                viewModel = model
                // Yalnızca yeni kayıtta ilk tutara odaklanılır; düzenlemede
                // klavye kendiliğinden açılmaz.
                if !model.isEditing, let first = model.rows.first {
                    focusedField = .amount(first.id)
                }
            }
        }
        .presentationDragIndicator(.visible)
    }

    // MARK: - Form

    @ViewBuilder
    private func form(_ viewModel: TransactionEditorViewModel) -> some View {
        @Bindable var viewModel = viewModel

        ScrollViewReader { proxy in
            Form {
                // Tür
                Section {
                    Picker("Tür", selection: $viewModel.type) {
                        ForEach(TransactionType.allCases) { type in
                            Text(type.title).tag(type)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: viewModel.type) { _, _ in viewModel.typeDidChange() }
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 8, trailing: 0))

                if viewModel.isEditing, let row = $viewModel.rows.first {
                    editSections(row, viewModel: viewModel)
                } else {
                    ForEach(Array($viewModel.rows.enumerated()), id: \.element.wrappedValue.id) { index, row in
                        entrySection(row, number: index + 1, viewModel: viewModel)
                            .id(row.wrappedValue.id)
                    }

                    Section {
                        Button {
                            addRow(viewModel, proxy: proxy)
                        } label: {
                            Label("Satır ekle", systemImage: "plus.circle.fill")
                        }
                        TipView(MultiEntryTip())
                    } footer: {
                        Text("Boş satırlar kaydedilmez. Tarih ve ödeme yöntemi için \"Ayrıntılar\"a dokunun.")
                    }
                }

                if let errorMessage = viewModel.errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(AppTheme.expense)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                // Klavyenin üstünde her zaman: (yeni kayıtta) satır ekle / sonraki ve Bitti.
                ToolbarItemGroup(placement: .keyboard) {
                    if !viewModel.isEditing {
                        Button {
                            addRow(viewModel, proxy: proxy)
                        } label: {
                            Label("Satır ekle", systemImage: "plus")
                        }
                        Spacer()
                        Button("Sonraki") { moveToNextField(viewModel, proxy: proxy) }
                    } else {
                        Spacer()
                    }
                    Button("Bitti") { focusedField = nil }
                        .fontWeight(.semibold)
                }
            }
            .onChange(of: session.dataVersion) { _, _ in
                // Ayarlardan dönüldüğünde seçim hâlâ geçerli mi?
                viewModel.typeDidChange()
            }
            .onAppear { scrollProxy = proxy }
        }
    }

    // MARK: - Düzenleme (tek kayıt)

    @ViewBuilder
    private func editSections(_ row: Binding<TransactionEntryRow>, viewModel: TransactionEditorViewModel) -> some View {
        Section("Tutar") {
            amountRow(row, viewModel: viewModel)
            quickAmounts(row, viewModel: viewModel)
            convertedRow(row.wrappedValue.draft)
        }

        Section {
            categoryRow(row, viewModel: viewModel)
        } header: {
            CategorySectionHeader()
        }

        Section("Not (opsiyonel)") {
            noteField(row, viewModel: viewModel, axis: .vertical)
        }

        Section("Ödeme Yöntemi") {
            paymentRows(row, viewModel: viewModel)
        }

        Section {
            dateRows(row)
        } header: {
            Text("Tarih")
        } footer: {
            if row.wrappedValue.draft.isRecurring {
                Text("Başlangıç ve bitiş günleri dahil olmak üzere seçilen her dönem için ayrı bir gelir/gider kaydı oluşturulur.")
            }
        }
    }

    // MARK: - Yeni kayıt (kompakt satır)

    @ViewBuilder
    private func entrySection(
        _ row: Binding<TransactionEntryRow>,
        number: Int,
        viewModel: TransactionEditorViewModel
    ) -> some View {
        let isInvalid = viewModel.isInvalid(row.wrappedValue)
        let background = isInvalid ? AppTheme.expense.opacity(0.08) : Color(.secondarySystemGroupedBackground)

        Section {
            Group {
                amountRow(row, viewModel: viewModel)
                convertedRow(row.wrappedValue.draft)
                categoryRow(row, viewModel: viewModel)
                noteField(row, viewModel: viewModel, axis: .horizontal)

                DisclosureGroup(isExpanded: row.showsDetails) {
                    quickAmounts(row, viewModel: viewModel)
                    paymentRows(row, viewModel: viewModel)
                    dateRows(row)
                } label: {
                    LabeledContent("Ayrıntılar") {
                        Text(detailsSummary(row.wrappedValue.draft))
                            .font(.footnote)
                            .lineLimit(1)
                    }
                }
            }
            .listRowBackground(background)
        } header: {
            HStack {
                if isInvalid {
                    Label("Tutar ve kategori gerekli", systemImage: "exclamationmark.circle.fill")
                        .foregroundStyle(AppTheme.expense)
                } else {
                    Text("Kayıt \(number)")
                }
                Spacer()
                if viewModel.rows.count > 1 {
                    Button {
                        withAnimation { viewModel.removeRow(id: row.wrappedValue.id) }
                    } label: {
                        Image(systemName: "trash")
                    }
                    .foregroundStyle(AppTheme.expense)
                    .accessibilityLabel("Satırı sil")
                }
            }
            .textCase(nil)
        }
    }

    /// "Bugün 14:30 · Nakit" gibi kapalı ayrıntı özeti.
    private func detailsSummary(_ draft: TransactionDraft) -> String {
        let calendar = Calendar.turkish
        let day = calendar.isDateInToday(draft.date)
            ? L10n.text("Bugün")
            : Formatters.shortDay.string(from: draft.date)
        var parts = [day, draft.paymentMethod.shortTitle]
        if draft.isRecurring { parts.append(draft.recurrenceFrequency.shortTitle) }
        return parts.joined(separator: " · ")
    }

    // MARK: - Ortak satırlar

    private func amountRow(_ row: Binding<TransactionEntryRow>, viewModel: TransactionEditorViewModel) -> some View {
        let id = row.wrappedValue.id
        return HStack(spacing: 12) {
            AmountField(
                amount: row.draft.amount,
                tint: viewModel.type.tintColor,
                fontSize: viewModel.isEditing ? 34 : 28
            )
            .focused($focusedField, equals: .amount(id))

            Picker("Para birimi", selection: row.draft.currency) {
                ForEach(Currency.allCases) { currency in
                    Text(currency.displayName).tag(currency)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
        }
    }

    @ViewBuilder
    private func convertedRow(_ draft: TransactionDraft) -> some View {
        if draft.currency != settings.mainCurrency,
           let converted = converter.convert(draft.amount, from: draft.currency) {
            LabeledContent("Karşılığı") {
                Text(Formatters.money(converted, currency: settings.mainCurrency))
                    .foregroundStyle(.secondary)
            }
            .font(.footnote)
        }
    }

    /// Hızlı tutar ekleme
    private func quickAmounts(_ row: Binding<TransactionEntryRow>, viewModel: TransactionEditorViewModel) -> some View {
        let id = row.wrappedValue.id
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button {
                    viewModel.clearAmount(rowID: id)
                } label: {
                    Label("Sıfırla", systemImage: "arrow.counterclockwise")
                        .font(.caption)
                }
                .buttonStyle(.bordered)

                ForEach(viewModel.quickAmounts, id: \.self) { value in
                    Button("+\(Int(value))") {
                        viewModel.applyQuickAmount(value, rowID: id)
                    }
                    .font(.caption.weight(.medium))
                    .buttonStyle(.bordered)
                }
            }
            .padding(.vertical, 2)
        }
    }

    @ViewBuilder
    private func categoryRow(_ row: Binding<TransactionEntryRow>, viewModel: TransactionEditorViewModel) -> some View {
        if viewModel.hasNoCategories {
            CategoryEmptyRow(message: "Bu türde kategori yok. Eklemek için dokunun.")
        } else {
            CategoryMenuPicker(
                categories: viewModel.availableCategories,
                selection: row.draft.categoryID
            )
        }
    }

    private func noteField(
        _ row: Binding<TransactionEntryRow>,
        viewModel: TransactionEditorViewModel,
        axis: Axis
    ) -> some View {
        let id = row.wrappedValue.id
        return TextField(
            axis == .vertical ? "Örn. Market alışverişi" : "Not (opsiyonel)",
            text: row.draft.note,
            axis: axis
        )
        .lineLimit(axis == .vertical ? 1...4 : 1...1)
        .focused($focusedField, equals: .note(id))
        .submitLabel(viewModel.isEditing ? .done : .next)
        .onSubmit {
            if !viewModel.isEditing { moveToNextField(viewModel, proxy: scrollProxy) }
        }
    }

    @ViewBuilder
    private func paymentRows(_ row: Binding<TransactionEntryRow>, viewModel: TransactionEditorViewModel) -> some View {
        let id = row.wrappedValue.id
        Picker(selection: row.draft.paymentMethod) {
            ForEach(PaymentMethod.allCases) { method in
                Label(method.title, systemImage: method.systemImage).tag(method)
            }
        } label: {
            Text("Yöntem")
        }
        .pickerStyle(.menu)
        .onChange(of: row.wrappedValue.draft.paymentMethod) { _, _ in
            viewModel.paymentMethodDidChange(rowID: id)
        }

        if row.wrappedValue.draft.paymentMethod.requiresBank {
            BankPickerRow(
                banks: viewModel.availableBanks,
                selection: row.draft.bankID
            )
        }
    }

    @ViewBuilder
    private func dateRows(_ row: Binding<TransactionEntryRow>) -> some View {
        let draft = row.wrappedValue.draft

        DatePicker(
            draft.isRecurring ? "Başlangıç tarihi" : "Tarih",
            selection: row.draft.date,
            displayedComponents: [.date, .hourAndMinute]
        )
        .environment(\.locale, Formatters.locale)
        .onChange(of: draft.date) { _, startDate in
            guard row.wrappedValue.draft.isRecurring, row.wrappedValue.draft.recurrenceEndDate < startDate else { return }
            row.wrappedValue.draft.recurrenceEndDate = startDate.adding(.year, 1)
        }

        Toggle(isOn: row.draft.isRecurring) {
            Label("Tekrarlayan kayıt", systemImage: "repeat")
        }
        .onChange(of: draft.isRecurring) { _, isRecurring in
            guard isRecurring, row.wrappedValue.draft.recurrenceEndDate < row.wrappedValue.draft.date else { return }
            row.wrappedValue.draft.recurrenceEndDate = row.wrappedValue.draft.date.adding(.year, 1)
        }

        if draft.isRecurring {
            Picker("Tekrarlama", selection: row.draft.recurrenceFrequency) {
                ForEach(RecurrenceFrequency.allCases) { frequency in
                    Text(frequency.title).tag(frequency)
                }
            }
            .pickerStyle(.segmented)

            DatePicker(
                "Bitiş tarihi",
                selection: row.draft.recurrenceEndDate,
                in: draft.date...,
                displayedComponents: .date
            )
            .environment(\.locale, Formatters.locale)

            Label(
                "\(draft.recurrenceOccurrenceCount) kayıt oluşturulacak",
                systemImage: "calendar.badge.plus"
            )
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
    }

    // MARK: - Klavye akışı

    private func addRow(_ viewModel: TransactionEditorViewModel, proxy: ScrollViewProxy?) {
        let id = withAnimation { viewModel.addRow() }
        focusedField = .amount(id)
        scroll(to: id, proxy: proxy)
    }

    /// Tutar → not → sonraki satırın tutarı; son satırdaysa yeni satır açılır.
    private func moveToNextField(_ viewModel: TransactionEditorViewModel, proxy: ScrollViewProxy?) {
        guard let current = focusedField else {
            if let first = viewModel.rows.first { focusedField = .amount(first.id) }
            return
        }
        switch current {
        case .amount(let id):
            focusedField = .note(id)
        case .note(let id):
            if let index = viewModel.index(of: id), index + 1 < viewModel.rows.count {
                let next = viewModel.rows[index + 1].id
                focusedField = .amount(next)
                scroll(to: next, proxy: proxy)
            } else {
                addRow(viewModel, proxy: proxy)
            }
        }
    }

    /// Yeni satır klavyenin üstünde görünsün diye, satır çizildikten sonra kaydırılır.
    private func scroll(to id: UUID, proxy: ScrollViewProxy?) {
        guard let proxy else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            withAnimation { proxy.scrollTo(id, anchor: .top) }
        }
    }

    private var converter: CurrencyConverter {
        CurrencyConverter(snapshot: exchangeRates.snapshot, mainCurrency: settings.mainCurrency)
    }
}

// MARK: - Kategori seçimi (açılır menü)

/// Kategori seçimi için yerinde açılan menü. Menüde kategori simgeleri kendi
/// renkleriyle görünür.
struct CategoryMenuPicker: View {
    let categories: [Category]
    @Binding var selection: UUID?

    var body: some View {
        Menu {
            Picker("Kategori", selection: $selection) {
                ForEach(categories) { category in
                    Label {
                        Text(category.name)
                    } icon: {
                        CategoryMenuIcon(iconName: category.iconName, colorHex: category.colorHex)
                    }
                    .tag(UUID?.some(category.id))
                }
            }
        } label: {
            HStack(spacing: 10) {
                if let selected = categories.first(where: { $0.id == selection }) {
                    CategoryIconBadge(iconName: selected.iconName, colorHex: selected.colorHex, size: 28)
                    Text(selected.name)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                } else {
                    Text("Kategori seçin")
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Kategori")
    }
}

/// Menülerde renkli kategori simgesi. Sistem menüleri simgeleri tek renge
/// boyadığı için renk görüntünün kendisine işlenir.
struct CategoryMenuIcon: View {
    let iconName: String
    let colorHex: String

    var body: some View {
        if let image = UIImage(systemName: iconName)?
            .withTintColor(UIColor(Color(hex: colorHex)), renderingMode: .alwaysOriginal) {
            Image(uiImage: image)
        } else {
            Image(systemName: iconName)
        }
    }
}
