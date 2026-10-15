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
                viewModel = model
                // Yalnızca yeni kayıtta ilk tutara odaklanılır; düzenlemede
                // klavye kendiliğinden açılmaz.
                var autoFocus = !model.isEditing
                #if DEBUG
                if ScreenshotSeeder.isRequested { autoFocus = false }
                #endif
                if autoFocus, let first = model.rows.first {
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
                    entrySection(row, number: 1, viewModel: viewModel)
                } else {
                    if !viewModel.favorites.isEmpty {
                        favoritesSection(viewModel)
                    }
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
                        Text("Boş satırlar kaydedilmez.")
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

    // MARK: - Yeni kayıt (kompakt satır)

    @ViewBuilder
    private func entrySection(
        _ row: Binding<TransactionEntryRow>,
        number: Int,
        viewModel: TransactionEditorViewModel
    ) -> some View {
        let isInvalid = viewModel.isInvalid(row.wrappedValue)
        let background = isInvalid ? AppTheme.expense.opacity(0.08) : Color(.secondarySystemGroupedBackground)

        // Sıra: tarih üstte, fiş en altta; yöntem ve para birimi tek satırda.
        Section {
            Group {
                dateRow(row)
                amountRow(row, viewModel: viewModel)
                MethodCurrencyRow(
                    method: row.draft.paymentMethod,
                    currency: row.draft.currency
                )
                convertedRow(row.wrappedValue.draft)
                categoryRow(row, viewModel: viewModel)
                noteField(row, viewModel: viewModel, axis: viewModel.isEditing ? .vertical : .horizontal)
                receiptRow(row, viewModel: viewModel)
            }
            .listRowBackground(background)
        } header: {
            HStack {
                if isInvalid {
                    Label("Tutar ve kategori gerekli", systemImage: "exclamationmark.circle.fill")
                        .foregroundStyle(AppTheme.expense)
                } else if !viewModel.isEditing {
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

    // MARK: - Ortak satırlar

    private func amountRow(_ row: Binding<TransactionEntryRow>, viewModel: TransactionEditorViewModel) -> some View {
        let id = row.wrappedValue.id
        return HStack(spacing: 12) {
            AmountField(
                amount: row.draft.amount,
                tint: viewModel.type.tintColor,
                fontSize: viewModel.isEditing ? 34 : 28,
                currency: row.wrappedValue.draft.currency
            )
            .focused($focusedField, equals: .amount(id))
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

    @ViewBuilder
    private func categoryRow(_ row: Binding<TransactionEntryRow>, viewModel: TransactionEditorViewModel) -> some View {
        if viewModel.hasNoCategories {
            CategoryEmptyRow(message: "Bu türde kategori yok. Eklemek için dokunun.")
        } else {
            let id = row.wrappedValue.id
            CategoryMenuPicker(
                categories: viewModel.availableCategories,
                selection: Binding(
                    get: { row.wrappedValue.draft.categoryID },
                    set: {
                        row.wrappedValue.draft.categoryID = $0
                        viewModel.categoryDidChange(rowID: id)
                    }
                )
            )
        }
    }

    /// Fiş fotoğrafı; eklenince tutar, tarih ve mağaza adı fişten okunur.
    private func receiptRow(_ row: Binding<TransactionEntryRow>, viewModel: TransactionEditorViewModel) -> some View {
        let id = row.wrappedValue.id
        return ReceiptRow(imageData: row.draft.receiptImageData) { image in
            let result = await ReceiptScanner.scan(image)
            viewModel.applyReceipt(result, rowID: id)
        }
    }

    /// Sık girilen kayıtlar: dokununca satırı doldurur.
    private func favoritesSection(_ viewModel: TransactionEditorViewModel) -> some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(viewModel.favorites) { favorite in
                        Button {
                            withAnimation { viewModel.applyFavorite(favorite) }
                        } label: {
                            FavoriteChip(
                                favorite: favorite,
                                category: viewModel.availableCategories.first { $0.id == favorite.categoryID }
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 2)
            }
        } header: {
            Text("Sık kullanılanlar")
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
        .onChange(of: row.wrappedValue.draft.note) { _, _ in viewModel.noteDidChange(rowID: id) }
        .onSubmit {
            if !viewModel.isEditing { moveToNextField(viewModel, proxy: scrollProxy) }
        }
    }

    private func dateRow(_ row: Binding<TransactionEntryRow>) -> some View {
        DatePicker(
            "Tarih",
            selection: row.draft.date,
            displayedComponents: [.date, .hourAndMinute]
        )
        .environment(\.locale, Formatters.locale)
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

// MARK: - Favori çipi

/// "☕ Kahve ₺85" — sık girilen kaydın kısa görünümü.
private struct FavoriteChip: View {
    let favorite: FavoriteEntry
    let category: Category?

    var body: some View {
        HStack(spacing: 6) {
            CategoryIconBadge(
                iconName: category?.iconName ?? "star.fill",
                colorHex: category?.colorHex ?? "#889096",
                size: 22
            )
            Text(favorite.note.isEmpty ? (category?.name ?? "") : favorite.note)
                .lineLimit(1)
            Text(Formatters.money(favorite.amount, currency: favorite.currency))
                .foregroundStyle(.secondary)
        }
        .font(.footnote.weight(.medium))
        .padding(.leading, 6)
        .padding(.trailing, 10)
        .padding(.vertical, 6)
        .background(Color(.tertiarySystemFill), in: Capsule())
    }
}

// MARK: - Yöntem ve para birimi

/// Ödeme yöntemi ve para birimi yan yana iki küçük menü: "Nakit ⌄   ₺ TRY ⌄".
struct MethodCurrencyRow: View {
    @Binding var method: PaymentMethod
    @Binding var currency: Currency

    var body: some View {
        HStack(spacing: 10) {
            Menu {
                Picker("Yöntem", selection: $method) {
                    ForEach(PaymentMethod.allCases) { item in
                        Label(item.title, systemImage: item.systemImage).tag(item)
                    }
                }
            } label: {
                chip(systemImage: method.systemImage, title: method.title)
            }
            .accessibilityLabel(L10n.format("Yöntem: %@", method.title))

            Menu {
                Picker("Para birimi", selection: $currency) {
                    ForEach(Currency.allCases) { item in
                        Text("\(item.symbol)  \(item.title)").tag(item)
                    }
                }
            } label: {
                chip(systemImage: nil, title: currency.displayName)
            }
            .accessibilityLabel(L10n.format("Para birimi: %@", currency.title))

            Spacer(minLength: 0)
        }
        .buttonStyle(.borderless)
    }

    private func chip(systemImage: String?, title: String) -> some View {
        HStack(spacing: 6) {
            if let systemImage {
                Image(systemName: systemImage)
            }
            Text(title)
                .lineLimit(1)
            Image(systemName: "chevron.down")
                .font(.caption2.weight(.bold))
                .foregroundStyle(.secondary)
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(.primary)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(.tertiarySystemFill), in: Capsule())
    }
}
