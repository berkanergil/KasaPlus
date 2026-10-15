import SwiftUI
import TipKit

struct DashboardView: View {

    let onQuickAdd: (TransactionType) -> Void
    let onShowPlannedPayments: () -> Void

    @Environment(AppSession.self) private var session
    @Environment(AppSettings.self) private var settings
    @Environment(ExchangeRateService.self) private var exchangeRates

    @State private var viewModel: DashboardViewModel?
    @State private var editorMode: TransactionEditorView.Mode?
    @State private var paidConfirmation: PlannedPayment?
    @State private var pendingDeletion: FinanceTransaction?
    @State private var isBudgetManagerPresented = false

    var body: some View {
        NavigationStack {
            ScrollView {
                if let viewModel {
                    content(viewModel)
                } else {
                    ProgressView().padding(.top, 60)
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Varlıklarım")
            // Büyük başlık yerine başlık, selamlama ve profil menüsü tek satırda.
            .toolbar(.hidden, for: .navigationBar)
            .refreshable {
                await exchangeRates.refresh()
                viewModel?.load()
            }
        }
        .task { prepare() }
        .onChange(of: session.dataVersion) { _, _ in viewModel?.load() }
        .onChange(of: settings.mainCurrency) { _, _ in refreshConverter() }
        .onChange(of: exchangeRates.snapshot) { _, _ in refreshConverter() }
        .sheet(item: $editorMode) { mode in
            TransactionEditorView(mode: mode)
        }
        .confirmationDialog(
            "Bu işlemi silmek istediğinize emin misiniz?",
            isPresented: Binding(
                get: { pendingDeletion != nil },
                set: { if !$0 { pendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Sil", role: .destructive) {
                if let pendingDeletion {
                    session.deleteTransaction(id: pendingDeletion.id)
                    Haptics.delete()
                    viewModel?.load()
                }
                pendingDeletion = nil
            }
            Button("Vazgeç", role: .cancel) { pendingDeletion = nil }
        } message: {
            Text("Bu işlem geri alınamaz.")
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
            Button("Vazgeç", role: .cancel) { paidConfirmation = nil }
        } message: {
            if let paidConfirmation {
                Text("\(paidConfirmation.title) — \(Formatters.money(paidConfirmation.amount, currency: paidConfirmation.currency)) tutarında bir gider kaydı oluşturulacak.")
            }
        }
    }

    // MARK: - Yaklaşan planlı ödemeler

    @ViewBuilder
    private func upcomingPaymentsCard() -> some View {
        let upcoming = Array(session.upcomingPlannedPayments(within: 7).prefix(4))
        if !upcoming.isEmpty {
            CardContainer {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Label("Yaklaşan Ödemeler", systemImage: "calendar.badge.clock")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Button("Tümü") { onShowPlannedPayments() }
                            .font(.caption.weight(.semibold))
                    }

                    ForEach(Array(upcoming.enumerated()), id: \.element.id) { index, payment in
                        HStack(spacing: 12) {
                            CategoryIconBadge(
                                iconName: session.category(id: payment.categoryID)?.iconName ?? "calendar",
                                colorHex: session.category(id: payment.categoryID)?.colorHex ?? "#889096",
                                size: 32
                            )
                            VStack(alignment: .leading, spacing: 2) {
                                Text(payment.title)
                                    .font(.footnote.weight(.medium))
                                    .lineLimit(1)
                                Text(payment.dueDescription())
                                    .font(.caption2)
                                    .foregroundStyle(payment.isOverdue() ? AppTheme.expense : .secondary)
                            }
                            Spacer(minLength: 8)
                            VStack(alignment: .trailing, spacing: 4) {
                                Text(Formatters.money(payment.amount, currency: payment.currency))
                                    .font(.footnote.weight(.semibold))
                                    .lineLimit(1)
                                Button("Ödedim") { paidConfirmation = payment }
                                    .font(.caption2.weight(.semibold))
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                            }
                        }

                        if index < upcoming.count - 1 {
                            Divider().padding(.leading, 44)
                        }
                    }
                }
            }
        }
    }

    // MARK: - İçerik

    @ViewBuilder
    private func content(_ viewModel: DashboardViewModel) -> some View {
        @Bindable var viewModel = viewModel

        AdaptiveCardColumns {
            // Başlık + selamlama + profil menüsü
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Varlıklarım")
                        .font(.title2.bold())
                    Text(greetingLine(viewModel))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                // Diğer sekmelerin başlıklarıyla aynı 1 pt içeriden başlar.
                .padding(.leading, 1)
                Spacer(minLength: 8)
                ProfileSwitcherMenu()
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Para birimi hesapları: kaydırılan kartlar
            assetCarousel(viewModel)

            // iOS 26'da ekleme, sekme çubuğunun üstündeki araç çubuğunda.
            if #available(iOS 26.0, *) {} else {
                HStack(spacing: 12) {
                    QuickAddButton(type: .income) { onQuickAdd(.income) }
                    QuickAddButton(type: .expense) { onQuickAdd(.expense) }
                }
            }

            TipView(FirstEntryTip())
            TipView(SiriTip())
        } leading: {
            if let asset = viewModel.selectedAsset, !asset.methods.isEmpty {
                methodsCard(asset)
            }

            // Bütçe
            if !viewModel.budgetProgress.isEmpty {
                budgetCard(viewModel)
            }
        } trailing: {
            // Yaklaşan planlı ödemeler
            upcomingPaymentsCard()

            // Son hareketler (seçili para biriminde)
            recentCard(viewModel)
        }
        .onChange(of: viewModel.selectedCurrency) { _, _ in viewModel.refreshRecent() }
    }

    private func greetingLine(_ viewModel: DashboardViewModel) -> String {
        guard let name = session.user.displayName?.split(separator: " ").first, !name.isEmpty else {
            return viewModel.greeting
        }
        return "\(viewModel.greeting), \(name)"
    }

    // MARK: - Para birimi kartları

    @ViewBuilder
    private func assetCarousel(_ viewModel: DashboardViewModel) -> some View {
        @Bindable var viewModel = viewModel

        VStack(spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(viewModel.assets) { asset in
                        AssetCard(asset: asset)
                            .containerRelativeFrame(.horizontal) { width, _ in
                                viewModel.assets.count > 1 ? width * 0.86 : width
                            }
                            .id(Optional(asset.currency))
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $viewModel.selectedCurrency)
            .scrollClipDisabled()

            if viewModel.assets.count > 1 {
                HStack(spacing: 6) {
                    ForEach(viewModel.assets) { asset in
                        Circle()
                            .fill(asset.currency == viewModel.selectedAsset?.currency ? Color.primary : Color.secondary.opacity(0.35))
                            .frame(width: 6, height: 6)
                    }
                }
                if let total = viewModel.convertedTotal {
                    Text(L10n.format("Tüm para birimleri ≈ %@", Formatters.money(total, currency: viewModel.mainCurrency)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    /// Seçili para biriminde, ödeme yöntemlerine göre bakiye.
    private func methodsCard(_ asset: CurrencyAsset) -> some View {
        CardContainer {
            VStack(alignment: .leading, spacing: 12) {
                Text(L10n.format("Yöntemlere göre · %@", asset.currency.symbol))
                    .font(.subheadline.weight(.semibold))
                ForEach(asset.methods) { item in
                    HStack(spacing: 12) {
                        Image(systemName: item.method.systemImage)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(AppTheme.accent)
                            .frame(width: 32, height: 32)
                            .background(AppTheme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        Text(item.method.title)
                            .font(.subheadline)
                        Spacer(minLength: 8)
                        Text(Formatters.money(item.balance, currency: asset.currency, showsSign: true))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(item.balance >= 0 ? AppTheme.income : AppTheme.expense)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
            }
        }
    }

    // MARK: - Kartlar

    private func budgetCard(_ viewModel: DashboardViewModel) -> some View {
        CardContainer {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label(
                        L10n.format("Bütçe · %@", PeriodRange.make(period: .month, offset: 0).title),
                        systemImage: "gauge.with.dots.needle.33percent"
                    )
                    .font(.subheadline.weight(.semibold))
                    Spacer()
                    Button("Düzenle") { isBudgetManagerPresented = true }
                        .font(.caption.weight(.semibold))
                }
                ForEach(viewModel.budgetProgress.prefix(4)) { item in
                    BudgetProgressRow(progress: item, currency: settings.mainCurrency)
                }
            }
        }
        .sheet(isPresented: $isBudgetManagerPresented) {
            BudgetManagementView()
        }
    }

    private func recentCard(_ viewModel: DashboardViewModel) -> some View {
        CardContainer(padding: 12) {
            VStack(alignment: .leading, spacing: 8) {
                Text(L10n.format("Son hareketler · %@", viewModel.selectedAsset?.currency.symbol ?? ""))
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 4)

                if viewModel.recentTransactions.isEmpty {
                    EmptyStateView(
                        systemImage: "tray",
                        title: L10n.text("Kayıt yok"),
                        message: L10n.text("Bu dönemde henüz işlem eklenmemiş."),
                        actionTitle: L10n.text("Gider ekle"),
                        action: { onQuickAdd(.expense) }
                    )
                } else {
                    ForEach(Array(viewModel.recentTransactions.enumerated()), id: \.element.id) { index, item in
                        Button {
                            editorMode = .edit(transaction: item)
                        } label: {
                            TransactionRowView(
                                transaction: item,
                                category: viewModel.category(for: item),
                                converter: currentConverter
                            )
                            .padding(.horizontal, 4)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        // Kart bir liste olmadığından kaydırma yerine basılı tutma menüsü.
                        .contextMenu {
                            Button {
                                editorMode = .edit(transaction: item)
                            } label: {
                                Label("Düzenle", systemImage: "pencil")
                            }
                            Button(role: .destructive) {
                                pendingDeletion = item
                            } label: {
                                Label("Sil", systemImage: "trash")
                            }
                        }

                        if index < viewModel.recentTransactions.count - 1 {
                            Divider().padding(.leading, 54)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Kurulum

    private var currentConverter: CurrencyConverter {
        CurrencyConverter(snapshot: exchangeRates.snapshot, mainCurrency: settings.mainCurrency)
    }

    private func prepare() {
        if viewModel == nil {
            let model = DashboardViewModel(session: session, converter: currentConverter)
            model.load()
            viewModel = model
        } else {
            refreshConverter()
        }
    }

    private func refreshConverter() {
        viewModel?.updateConverter(currentConverter)
        viewModel?.load()
    }
}

// MARK: - Yardımcı görünümler

private struct QuickAddButton: View {
    let type: TransactionType
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "plus.circle.fill")
                    .font(.title3)
                Text(type.title)
                    .font(.subheadline.weight(.semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(type.tintColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .foregroundStyle(type.tintColor)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(type.title) ekle")
    }
}

struct LegendDot: View {
    let color: Color
    let title: String

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

/// Grafik eksenlerinde "12,5 B" gibi kısa sayı gösterimi.
enum CompactNumber {
    static func text(_ value: Double) -> String {
        let absValue = abs(value)
        let formatter = NumberFormatter()
        formatter.locale = Formatters.locale
        formatter.maximumFractionDigits = absValue >= 10_000 ? 0 : 1
        formatter.minimumFractionDigits = 0

        switch absValue {
        case 1_000_000...:
            let scaled = value / 1_000_000
            return (formatter.string(from: NSNumber(value: scaled)) ?? "0") + " M"
        case 1_000...:
            let scaled = value / 1_000
            return (formatter.string(from: NSNumber(value: scaled)) ?? "0") + " B"
        default:
            return formatter.string(from: NSNumber(value: value)) ?? "0"
        }
    }
}

// MARK: - Para birimi kartı

/// Banka uygulamalarındaki hesap kartı gibi: büyük para birimi simgesi, bakiye
/// ve bu ayki giriş/çıkış. Renk para birimine göre değişir.
private struct AssetCard: View {
    let asset: CurrencyAsset

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Text(asset.currency.symbol)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .frame(width: 44, height: 44)
                    .background(.white.opacity(0.22), in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(asset.currency.title)
                        .font(.subheadline.weight(.semibold))
                    Text(asset.currency.code)
                        .font(.caption)
                        .opacity(0.75)
                }
                Spacer()
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("Bakiye")
                    .font(.caption.weight(.medium))
                    .opacity(0.8)
                Text(Formatters.money(asset.balance, currency: asset.currency, showsSign: asset.balance < 0))
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .contentTransition(.numericText())
            }

            HStack(spacing: 10) {
                flow(title: L10n.text("Bu ay giren"), amount: asset.monthIncome, systemImage: "arrow.down.left")
                flow(title: L10n.text("Bu ay çıkan"), amount: asset.monthExpense, systemImage: "arrow.up.right")
            }
        }
        .foregroundStyle(.white)
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(colors: gradient, startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 24, style: .continuous)
        )
        .shadow(color: gradient[1].opacity(0.35), radius: 14, y: 8)
        .accessibilityElement(children: .combine)
    }

    private func flow(title: String, amount: Double, systemImage: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.caption.weight(.bold))
                .frame(width: 26, height: 26)
                .background(.white.opacity(0.2), in: Circle())
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(.caption2)
                    .opacity(0.8)
                Text(Formatters.money(amount, currency: asset.currency))
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var gradient: [Color] {
        switch asset.currency {
        case .TRY: return [Color(red: 0.18, green: 0.55, blue: 1.0), Color(red: 0.10, green: 0.32, blue: 0.86)]
        case .USD: return [Color(red: 0.16, green: 0.72, blue: 0.47), Color(red: 0.05, green: 0.47, blue: 0.33)]
        case .EUR: return [Color(red: 0.45, green: 0.38, blue: 0.95), Color(red: 0.28, green: 0.20, blue: 0.74)]
        case .GBP: return [Color(red: 0.95, green: 0.50, blue: 0.24), Color(red: 0.80, green: 0.28, blue: 0.20)]
        }
    }
}
