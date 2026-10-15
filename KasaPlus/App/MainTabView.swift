import SwiftUI

struct MainTabView: View {

    @Environment(AppSession.self) private var session
    @Environment(NotificationRouter.self) private var router

    @State private var selectedTab: Tab = .dashboard
    @State private var quickAddType: TransactionType?
    @State private var isBudgetSheetPresented = false

    enum Tab: Hashable {
        case dashboard, transactions, planned, reports, settings
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            DashboardView(
                onQuickAdd: { quickAddType = $0 },
                onShowPlannedPayments: { selectedTab = .planned }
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

            ReportsView()
                .tabItem { Label("Raporlar", systemImage: "chart.pie.fill") }
                .tag(Tab.reports)

            SettingsView()
                .tabItem { Label("Ayarlar", systemImage: "gearshape.fill") }
                .tag(Tab.settings)
                // iCloud yedeği eşitlenemiyorsa kullanıcı fark etsin.
                .badge(CloudSyncMonitor.shared.needsAttention ? Text("!") : nil)
        }
        .quickAddAccessory(isEnabled: selectedTab != .settings) { quickAddType = $0 }
        .sheet(item: $quickAddType) { type in
            TransactionEditorView(mode: .create(type: type))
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
    @ViewBuilder
    func quickAddAccessory(isEnabled: Bool, _ action: @escaping (TransactionType) -> Void) -> some View {
        if #available(iOS 26.1, *) {
            tabViewBottomAccessory(isEnabled: isEnabled) { QuickAddToolbar(action: action) }
        } else if #available(iOS 26.0, *) {
            tabViewBottomAccessory { QuickAddToolbar(action: action) }
        } else {
            self
        }
    }
}

private struct QuickAddToolbar: View {
    let action: (TransactionType) -> Void

    var body: some View {
        HStack(spacing: 0) {
            button(.income, title: "Gelir ekle")
            Divider().frame(height: 22)
            button(.expense, title: "Gider ekle")
        }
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
