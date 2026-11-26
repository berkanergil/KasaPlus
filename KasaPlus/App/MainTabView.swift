import SwiftUI

struct MainTabView: View {

    @Environment(AppSession.self) private var session
    @Environment(NotificationRouter.self) private var router
    @Environment(AppSettings.self) private var settings

    @State private var selectedTab: Tab = .dashboard
    @State private var quickAddType: TransactionType?
    @State private var isBudgetSheetPresented = false
    @State private var plannedEditorRequest: PlannedPaymentEditorRequest?
    @State private var reportExportRequest: ReportExportRequest?

    enum Tab: Hashable {
        case dashboard, transactions, planned, reports, settings
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            DashboardView(
                onQuickAdd: { quickAddType = $0 },
                onShowTransactions: { selectedTab = .transactions }
            )
            .tabItem { Label("Varlıklarım", systemImage: "banknote.fill") }
            .tag(Tab.dashboard)

            TransactionListView()
                .tabItem { Label("İşlemler", systemImage: "list.bullet.rectangle.fill") }
                .tag(Tab.transactions)

            PlannedPaymentListView(
                postponeRequestID: router.postponeRequestID,
                onPostponeHandled: { router.clearPostponeRequest() },
                openRequestID: router.openRequestID,
                onOpenHandled: { router.clearOpenRequest() }
            )
            .tabItem { Label("Planlı", systemImage: "calendar.badge.clock") }
            .tag(Tab.planned)
            .badge(overdueBadge)

            ReportsView(
                exportRequest: reportExportRequest,
                onExportHandled: { reportExportRequest = nil }
            )
                .tabItem { Label("Raporlar", systemImage: "chart.pie.fill") }
                .tag(Tab.reports)

            SettingsView()
                .tabItem { Label("Ayarlar", systemImage: "gearshape.fill") }
                .tag(Tab.settings)
                // iCloud yedeği eşitlenemiyorsa kullanıcı fark etsin.
                .badge(CloudSyncMonitor.shared.needsAttention ? Text("!") : nil)
        }
        .quickAddAccessory(
            isEnabled: selectedTab != .settings,
            centerAction: centerAction,
            { quickAddType = $0 }
        )
        .sheet(item: $quickAddType) { type in
            TransactionEditorView(mode: .create(type: type))
        }
        .sheet(item: $plannedEditorRequest) { request in
            PlannedPaymentEditorView(draft: request.draft)
        }
        // Widget, Kontrol Merkezi, Eylem Düğmesi
        .onChange(of: QuickAddRouter.shared.requestedType) { _, _ in applyQuickAddRequest() }
        // Bildirimden gelen yönlendirme: önce ödemenin profiline geçilir.
        .onChange(of: router.requestedProfileID) { _, _ in applyRequestedProfile() }
        .onChange(of: router.shouldOpenPlannedPayments) { _, shouldOpen in
            guard shouldOpen else { return }
            selectedTab = .planned
            router.shouldOpenPlannedPayments = false
        }
        .sheet(isPresented: $isBudgetSheetPresented) {
            BudgetManagementView()
        }
        .task {
            #if DEBUG
            openScreenshotScreen()
            #endif
            applyRequestedProfile()
            applyQuickAddRequest()
            if router.shouldOpenPlannedPayments {
                selectedTab = .planned
                router.shouldOpenPlannedPayments = false
            }
        }
        // Arka planda "Ödedim" ile işlenen bildirimin sonucu
        .alert(
            "Kasa+",
            isPresented: Binding(
                get: { router.lastActionMessage != nil },
                set: { if !$0 { router.clearMessage() } }
            )
        ) {
            Button("Tamam") { router.clearMessage() }
        } message: {
            Text(router.lastActionMessage ?? "")
        }
    }

    #if DEBUG
    /// Ekran görüntüsü kipinde istenen ekranı açar (bkz. `ScreenshotSeeder.screen`).
    private func openScreenshotScreen() {
        switch ScreenshotSeeder.screen {
        case "islemler": selectedTab = .transactions
        case "planli": selectedTab = .planned
        case "raporlar": selectedTab = .reports
        case "ayarlar": selectedTab = .settings
        case "coklu": quickAddType = .expense
        case "butce": isBudgetSheetPresented = true
        default: break
        }
    }
    #endif

    private func applyQuickAddRequest() {
        guard let type = QuickAddRouter.shared.requestedType else { return }
        QuickAddRouter.shared.requestedType = nil
        selectedTab = .dashboard
        quickAddType = type
    }

    private func applyRequestedProfile() {
        guard let profileID = router.requestedProfileID else { return }
        session.selectProfile(id: profileID)
        router.clearProfileRequest()
    }

    /// Alt çubuğun ortasında, sekmenin asıl işi (Planlı: ödeme planla, Raporlar: paylaş).
    private var centerAction: QuickAddCenterAction? {
        switch selectedTab {
        case .planned:
            return .plan {
                plannedEditorRequest = PlannedPaymentEditorRequest(
                    draft: .empty(currency: settings.defaultEntryCurrency)
                )
            }
        case .reports:
            return .share { reportExportRequest = ReportExportRequest(format: $0) }
        default:
            return nil
        }
    }

    /// Gecikmiş ödeme sayısı sekme rozetinde gösterilir.
    private var overdueBadge: Int {
        session.upcomingPlannedPayments(within: 0).count
    }
}

// MARK: - Gelir / Gider ekle araç çubuğu

private extension View {
    /// iOS 26'da sekme çubuğunun hemen üstünde, her sekmede görünen
    /// "Gelir ekle · Gider ekle" araç çubuğu. Eski sürümlerde Varlıklarım ve
    /// İşlemler ekranlarındaki düğmeler kullanılır. Ayarlar sekmesinde gizlenir (iOS 26.1+).
    /// Planlı ve Raporlar sekmelerinde ortada sekmenin asıl işi öne çıkar; gelir/gider
    /// yanlarda simge olarak kalır.
    @ViewBuilder
    func quickAddAccessory(
        isEnabled: Bool,
        centerAction: QuickAddCenterAction?,
        _ action: @escaping (TransactionType) -> Void
    ) -> some View {
        if #available(iOS 26.1, *) {
            tabViewBottomAccessory(isEnabled: isEnabled) {
                QuickAddToolbar(centerAction: centerAction, action: action)
            }
        } else if #available(iOS 26.0, *) {
            tabViewBottomAccessory {
                QuickAddToolbar(centerAction: centerAction, action: action)
            }
        } else {
            self
        }
    }
}

/// Raporlar sekmesinden gelen dışa aktarma isteği (bkz. `ReportsView`).
struct ReportExportRequest: Equatable {
    let id = UUID()
    let format: ReportsViewModel.ExportFormat
}

private enum QuickAddCenterAction {
    case plan(() -> Void)
    case share((ReportsViewModel.ExportFormat) -> Void)
}

private struct QuickAddToolbar: View {
    let centerAction: QuickAddCenterAction?
    let action: (TransactionType) -> Void

    var body: some View {
        HStack(spacing: 0) {
            if let centerAction {
                iconButton(.income, accessibilityLabel: "Gelir ekle")
                Divider().frame(height: 22)
                center(centerAction)
                Divider().frame(height: 22)
                iconButton(.expense, accessibilityLabel: "Gider ekle")
            } else {
                button(.income, title: "Gelir ekle")
                Divider().frame(height: 22)
                button(.expense, title: "Gider ekle")
            }
        }
        .animation(.snappy, value: centerAction == nil)
    }

    @ViewBuilder
    private func center(_ centerAction: QuickAddCenterAction) -> some View {
        switch centerAction {
        case .plan(let onPlan):
            Button(action: onPlan) {
                centerLabel("Ödeme planla", systemImage: "calendar.badge.plus")
            }
            .buttonStyle(.plain)
        case .share(let onShare):
            // Dönemin dökümü: muhasebeciye ya da kendine gönder.
            Menu {
                Button { onShare(.csv) } label: { Label("Excel (CSV)", systemImage: "tablecells") }
                Button { onShare(.pdf) } label: { Label("PDF raporu", systemImage: "doc.richtext") }
            } label: {
                centerLabel("Paylaş", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.plain)
        }
    }

    private func centerLabel(_ title: LocalizedStringKey, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(AppTheme.accent)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
    }

    private func iconButton(_ type: TransactionType, accessibilityLabel: LocalizedStringKey) -> some View {
        Button {
            action(type)
        } label: {
            Image(systemName: type == .income ? "plus.circle.fill" : "minus.circle.fill")
                .font(.title3)
                .foregroundStyle(type.tintColor)
                .frame(width: 64)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }

    private func button(_ type: TransactionType, title: LocalizedStringKey) -> some View {
        Button {
            action(type)
        } label: {
            Label(title, systemImage: type == .income ? "plus.circle.fill" : "minus.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(type.tintColor)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
