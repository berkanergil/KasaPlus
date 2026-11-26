import SwiftUI
import TipKit

struct PlannedPaymentListView: View {

    @Environment(AppSession.self) private var session
    @Environment(AppSettings.self) private var settings
    @Environment(ExchangeRateService.self) private var exchangeRates
    @Environment(NotificationService.self) private var notifications

    @State private var viewModel: PlannedPaymentListViewModel?
    @State private var editorRequest: PlannedPaymentEditorRequest?
    @State private var pendingDeletion: PlannedPayment?
    @State private var postponeTarget: PlannedPayment?
    @State private var paidConfirmation: PlannedPayment?

    /// Bildirimden "Ertele" ile gelindiğinde açılacak ödeme.
    let postponeRequestID: UUID?
    let onPostponeHandled: () -> Void
    /// Bildirime dokunularak gelindiğinde düzenleme ekranı açılacak ödeme.
    let openRequestID: UUID?
    let onOpenHandled: () -> Void

    var body: some View {
        NavigationStack {
            Group {
                if let viewModel {
                    content(viewModel)
                } else {
                    ProgressView()
                }
            }
            .navigationTitle("Planlı Ödemeler")
            // Başlık ve düğmeler içerikteki tek satırda (bkz. ScreenHeader).
            .toolbar(.hidden, for: .navigationBar)
        }
        .task { prepare() }
        .onChange(of: session.dataVersion) { _, _ in viewModel?.load() }
        .onChange(of: settings.mainCurrency) { _, _ in refreshConverter() }
        .onChange(of: exchangeRates.snapshot) { _, _ in refreshConverter() }
        .onChange(of: viewModel?.showsPaid) { _, _ in viewModel?.load() }
        .onChange(of: viewModel?.period) { _, _ in viewModel?.load() }
        .onChange(of: viewModel?.periodOffset) { _, _ in viewModel?.load() }
        .onChange(of: postponeRequestID) { _, newValue in openPostponeIfNeeded(newValue) }
        .onChange(of: openRequestID) { _, newValue in openEditorIfNeeded(newValue) }
        .sheet(item: $editorRequest) { request in
            PlannedPaymentEditorView(draft: request.draft)
        }
        .sheet(item: $postponeTarget) { payment in
            PostponeSheet(payment: payment) { newDate in
                session.postponePlannedPayment(id: payment.id, to: newDate)
            }
        }
        .confirmationDialog(
            "Planlanan ödemeyi sil",
            isPresented: Binding(
                get: { pendingDeletion != nil },
                set: { if !$0 { pendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Sil", role: .destructive) {
                if let pendingDeletion {
                    session.deletePlannedPayment(id: pendingDeletion.id)
                    Haptics.delete()
                }
                pendingDeletion = nil
            }
            Button("Vazgeç", role: .cancel) { pendingDeletion = nil }
        } message: {
            Text("Hatırlatmaları da iptal edilecek. Bu işlem geri alınamaz.")
        }
        .confirmationDialog(
            "Gidere eklensin mi?",
            isPresented: Binding(
                get: { paidConfirmation != nil },
                set: { if !$0 { paidConfirmation = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Ödedim, gidere ekle") {
                if let paidConfirmation, session.markPlannedPaymentPaid(id: paidConfirmation.id) { Haptics.success() }
                paidConfirmation = nil
            }
            Button("Ertele") {
                postponeTarget = paidConfirmation
                paidConfirmation = nil
            }
            Button("Vazgeç", role: .cancel) { paidConfirmation = nil }
        } message: {
            if let paidConfirmation {
                Text("\(paidConfirmation.title) — \(Formatters.money(paidConfirmation.amount, currency: paidConfirmation.currency)) tutarında bir gider kaydı oluşturulacak.")
            }
        }
    }

    // MARK: - İçerik

    @ViewBuilder
    private func content(_ viewModel: PlannedPaymentListViewModel) -> some View {
        @Bindable var viewModel = viewModel

        List {
            Section {
                ScreenHeader(title: "Planlı Ödemeler") {
                    // iOS 26'da alt çubuktaki "Ödeme planla" kullanılır (bkz. MainTabView).
                    if #available(iOS 26.0, *) {
                        // Başlık düğmeliyle aynı yükseklikte kalsın; hizası kaymasın.
                        Color.clear.frame(width: 0, height: 38)
                    } else {
                        Button {
                            editorRequest = PlannedPaymentEditorRequest(
                                draft: .empty(currency: settings.defaultEntryCurrency)
                            )
                        } label: {
                            HeaderIconLabel(systemName: "plus")
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Yeni planlı ödeme")
                    }
                }
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())

            TipView(PlannedPaymentsTip())
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())

            Section {
                VStack(spacing: 10) {
                PeriodBar(period: $viewModel.period, offset: $viewModel.periodOffset, allowsFuture: true)
                FilterChipRow {
                    Button {
                        withAnimation { viewModel.showsPaid.toggle() }
                    } label: {
                        FilterChipLabel(
                            title: viewModel.showsPaid ? L10n.text("Tamamlananları gizle") : L10n.text("Tamamlananları göster"),
                            systemImage: viewModel.showsPaid ? "eye.slash" : "checkmark.circle",
                            isActive: viewModel.showsPaid
                        )
                    }
                    .buttonStyle(.plain)
                }
                }
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())

            Section {
                VStack(alignment: .leading, spacing: 12) {
                    PlannedSummaryHeader(
                        pending: viewModel.rangePending,
                        paid: viewModel.rangePaid,
                        currency: settings.mainCurrency
                    )
                    if viewModel.overdueCount > 0 {
                        Label(L10n.format("%lld gecikmiş ödeme", viewModel.overdueCount), systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(AppTheme.expense)
                    }

                    if notifications.authorizationStatus == .denied {
                        InlineNotice(
                            systemImage: "bell.slash.fill",
                            message: L10n.text("Bildirimler kapalı. Hatırlatma alabilmek için iOS Ayarlar ▸ Kasa+ ▸ Bildirimler'i açın.")
                        )
                    } else if notifications.authorizationStatus == .notDetermined {
                        Button {
                            Task {
                                await notifications.requestAuthorizationIfNeeded()
                                session.scheduleReminders()
                            }
                        } label: {
                            Label("Hatırlatmalara izin ver", systemImage: "bell.badge")
                                .font(.footnote.weight(.medium))
                        }
                    }

                    if viewModel.hasUnconvertedAmounts {
                        InlineNotice(
                            systemImage: "exclamationmark.triangle.fill",
                            message: L10n.text("Bazı ödemelerin kuru bulunamadı; toplam çevrilmeden hesaplandı.")
                        )
                    }

                }
                .padding(.vertical, 4)
            }

            if viewModel.isEmpty {
                Section {
                    EmptyStateView(
                        systemImage: "calendar.badge.clock",
                        title: L10n.text("Planlı ödeme yok"),
                        message: L10n.text("Kira, fatura, çek veya tedarikçi ödemelerinizi buraya ekleyin. Seçtiğiniz zamanda hatırlatırız."),
                        actionTitle: L10n.text("Ödeme planla"),
                        action: {
                            editorRequest = PlannedPaymentEditorRequest(
                                draft: .empty(currency: settings.defaultEntryCurrency)
                            )
                        }
                    )
                    .listRowBackground(Color.clear)
                }
            } else {
                ForEach(viewModel.sections) { section in
                    Section {
                        ForEach(section.items) { payment in
                            HStack(spacing: 10) {
                                Button {
                                    editorRequest = PlannedPaymentEditorRequest(
                                        draft: PlannedPaymentDraft(payment: payment)
                                    )
                                } label: {
                                    PlannedPaymentRowView(
                                        payment: payment,
                                        category: viewModel.category(for: payment),
                                        secondaryAmountText: viewModel.secondaryAmountText(for: payment)
                                    )
                                }
                                .buttonStyle(.plain)

                                // Vadesi yaklaşan ya da geçen ödemede kaydırmadan "Ödedim".
                                if payment.status == .pending && payment.daysRemaining() <= 7 {
                                    // .borderless: listede satırın dokunuşunu ele geçirmesin.
                                    Button {
                                        paidConfirmation = payment
                                    } label: {
                                        Text("Ödedim")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(AppTheme.income)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 7)
                                            .background(AppTheme.income.opacity(0.15), in: Capsule())
                                    }
                                    .buttonStyle(.borderless)
                                }
                            }
                            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                if payment.status == .pending {
                                    Button {
                                        paidConfirmation = payment
                                    } label: {
                                        Label("Ödedim", systemImage: "checkmark.circle.fill")
                                    }
                                    .tint(AppTheme.income)
                                } else {
                                    Button {
                                        session.markPlannedPaymentPending(id: payment.id)
                                    } label: {
                                        Label("Geri al", systemImage: "arrow.uturn.backward")
                                    }
                                    .tint(.orange)
                                }
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    pendingDeletion = payment
                                } label: {
                                    Label("Sil", systemImage: "trash")
                                }
                                if payment.status == .pending {
                                    Button {
                                        postponeTarget = payment
                                    } label: {
                                        Label("Ertele", systemImage: "calendar.badge.plus")
                                    }
                                    .tint(AppTheme.accent)
                                }
                            }
                        }
                    } header: {
                        Label(section.title, systemImage: section.systemImage)
                            .font(.caption)
                            .textCase(nil)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .readableListWidth()
        .refreshable {
            await exchangeRates.refresh()
            viewModel.load()
        }
    }

    // MARK: - Kurulum

    private var currentConverter: CurrencyConverter {
        CurrencyConverter(snapshot: exchangeRates.snapshot, mainCurrency: settings.mainCurrency)
    }

    private func prepare() {
        if viewModel == nil {
            let model = PlannedPaymentListViewModel(session: session, converter: currentConverter)
            model.load()
            viewModel = model
        } else {
            refreshConverter()
        }
        openPostponeIfNeeded(postponeRequestID)
        openEditorIfNeeded(openRequestID)
    }

    private func refreshConverter() {
        viewModel?.updateConverter(currentConverter)
        viewModel?.load()
    }

    private func openPostponeIfNeeded(_ id: UUID?) {
        guard let id, let payment = session.plannedPayment(id: id) else { return }
        postponeTarget = payment
        onPostponeHandled()
    }

    private func openEditorIfNeeded(_ id: UUID?) {
        guard let id else { return }
        if let payment = session.plannedPayment(id: id) {
            editorRequest = PlannedPaymentEditorRequest(draft: PlannedPaymentDraft(payment: payment))
        }
        onOpenHandled()
    }
}

/// `sheet(item:)` için kimlikli kap.
struct PlannedPaymentEditorRequest: Identifiable {
    let id = UUID()
    var draft: PlannedPaymentDraft
}

// MARK: - Dönem özeti

/// Bekleyen tutar büyük; altında ödenen payını gösteren çubuk ve ödenen/toplam.
private struct PlannedSummaryHeader: View {
    let pending: Double
    let paid: Double
    let currency: Currency

    private var total: Double { pending + paid }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Bekleyen")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(Formatters.money(pending, currency: currency))
                    .font(.system(.title, design: .rounded).weight(.bold))
                    .foregroundStyle(pending > 0 ? AppTheme.expense : Color.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .contentTransition(.numericText())
            }
            ProgressView(value: total > 0 ? paid / total : 0)
                .tint(AppTheme.income)
                .animation(.snappy, value: paid)
            HStack {
                Label {
                    Text(L10n.format("Ödenen %@", Formatters.money(paid, currency: currency)))
                } icon: {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(AppTheme.income)
                }
                Spacer(minLength: 8)
                Text(L10n.format("Toplam %@", Formatters.money(total, currency: currency)))
                    .foregroundStyle(.secondary)
            }
            .font(.footnote.weight(.medium))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
        .accessibilityElement(children: .combine)
    }
}
