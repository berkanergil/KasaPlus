import UIKit
import SwiftUI

struct PlannedPaymentEditorView: View {

    @Environment(AppSession.self) private var session
    @Environment(AppSettings.self) private var settings
    @Environment(ExchangeRateService.self) private var exchangeRates
    @Environment(NotificationService.self) private var notifications
    @Environment(\.dismiss) private var dismiss

    @State var draft: PlannedPaymentDraft
    @State private var errorMessage: String?

    private var isEditing: Bool { draft.id != nil }

    private var expenseCategories: [Category] { session.categories(for: .expense) }

    var body: some View {
        NavigationStack {
            Form {
                Section("Ödeme") {
                    TextField("Başlık — örn. Dükkân kirası", text: $draft.title)
                        .textInputAutocapitalization(.sentences)
                }

                Section("Tutar") {
                    AmountField(
                        amount: $draft.amount,
                        tint: AppTheme.expense,
                        fontSize: 30,
                        currency: draft.currency
                    )
                    MethodCurrencyRow(method: $draft.paymentMethod, currency: $draft.currency)

                    if draft.currency != settings.mainCurrency,
                       let converted = converter.convert(draft.amount, from: draft.currency) {
                        LabeledContent("Karşılığı") {
                            Text(Formatters.money(converted, currency: settings.mainCurrency))
                                .foregroundStyle(.secondary)
                        }
                        .font(.footnote)
                    }
                }

                Section("Vade") {
                    DatePicker(
                        "Vade tarihi",
                        selection: $draft.dueDate,
                        displayedComponents: [.date, .hourAndMinute]
                    )
                    .environment(\.locale, Formatters.locale)
                }

                Section {
                    Toggle(isOn: $draft.reminderEnabled) {
                        Label("Hatırlat", systemImage: "bell.badge")
                    }
                    if draft.reminderEnabled {
                        ReminderOffsetsMenu(selection: $draft.reminderOffsets)
                        Picker(selection: $draft.reminderRepeat) {
                            ForEach(ReminderRepeat.allCases) { option in
                                Text(option.title).tag(option)
                            }
                        } label: {
                            Label("Yinele", systemImage: "arrow.clockwise")
                        }
                        .pickerStyle(.menu)
                    }
                } header: {
                    Text("Hatırlatma")
                } footer: {
                    if draft.reminderEnabled, draft.reminderRepeat != .none {
                        Text("Vade geçtikten sonra, ödendi olarak işaretleyene kadar seçilen sıklıkta yeniden hatırlatılır.")
                    }
                }

                Section {
                    if expenseCategories.isEmpty {
                        CategoryEmptyRow(message: "Gider kategorisi yok. Eklemek için dokunun.")
                    } else {
                        CategoryMenuPicker(
                            categories: expenseCategories,
                            selection: $draft.categoryID
                        )
                    }
                } header: {
                    CategorySectionHeader()
                }

                Section("Not (opsiyonel)") {
                    TextField("Örn. 3 aylık peşin", text: $draft.note, axis: .vertical)
                        .lineLimit(1...4)
                }

                // Fatura, sözleşme, çek vb. Eklenince boş tutar ve başlık belgeden doldurulur.
                Section {
                    ReceiptRow(
                        imageData: $draft.receiptImageData,
                        titles: .document
                    ) { image in
                        let result = await ReceiptScanner.scan(image)
                        if draft.amount == 0, let amount = result.amount { draft.amount = amount }
                        if draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                           let merchant = result.merchant {
                            draft.title = merchant
                        }
                    }
                } footer: {
                    if draft.isRecurring && !isEditing {
                        Text("Fotoğraf yalnızca ilk ödemeye eklenir.")
                    }
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(AppTheme.expense)
                    }
                }
            }
            .navigationTitle(isEditing ? "Ödemeyi Düzenle" : "Yeni Planlı Ödeme")
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Bitti") {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    }
                    .fontWeight(.semibold)
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Vazgeç") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") { save() }
                        .fontWeight(.semibold)
                        .disabled(!draft.isValid)
                }
            }
            .task {
                if draft.categoryID == nil {
                    draft.categoryID = expenseCategories.first?.id
                }
            }
            .onChange(of: session.dataVersion) { _, _ in
                // Kategori yönetiminden dönüldüğünde seçim hâlâ geçerli mi?
                if draft.categoryID == nil
                    || !expenseCategories.contains(where: { $0.id == draft.categoryID }) {
                    draft.categoryID = expenseCategories.first?.id
                }
            }
        }
        .presentationDragIndicator(.visible)
    }

    private var converter: CurrencyConverter {
        CurrencyConverter(snapshot: exchangeRates.snapshot, mainCurrency: settings.mainCurrency)
    }

    private func save() {
        guard draft.isValid else {
            Haptics.error()
            errorMessage = L10n.text("Başlık, tutar ve kategori zorunludur.")
            return
        }
        if session.savePlannedPayment(draft) {
            Haptics.success()
            if draft.reminderEnabled {
                Task {
                    await notifications.requestAuthorizationIfNeeded()
                    session.scheduleReminders()
                }
            }
            dismiss()
        } else {
            errorMessage = session.lastErrorMessage ?? L10n.text("Kayıt kaydedilemedi.")
        }
    }
}

// MARK: - Hatırlatma zamanları (çoklu seçim)

/// "Vade anında, 1 gün önce ⌄" — birden çok hatırlatma zamanı seçilebilen menü.
struct ReminderOffsetsMenu: View {
    @Binding var selection: Set<ReminderOffset>

    var body: some View {
        Menu {
            ForEach(ReminderOffset.allCases) { offset in
                Toggle(offset.title, isOn: Binding(
                    get: { selection.contains(offset) },
                    set: { isOn in
                        if isOn { selection.insert(offset) } else { selection.remove(offset) }
                    }
                ))
            }
        } label: {
            HStack {
                Label("Ne zaman", systemImage: "clock")
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
                Text(summary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.semibold))
            }
        }
        .menuActionDismissBehavior(.disabled)
    }

    private var summary: String {
        let chosen = ReminderOffset.allCases.filter { selection.contains($0) }
        guard !chosen.isEmpty else { return L10n.text("Seçilmedi") }
        return chosen.map(\.title).joined(separator: ", ")
    }
}
