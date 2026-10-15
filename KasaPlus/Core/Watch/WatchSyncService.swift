import Foundation
import UIKit
import WatchConnectivity
import WidgetKit

/// Bu süreçte bir Siri/Kestirmeler eylemi başladı mı? Eylemler `init` içinde işaretler.
enum IntentActivity {
    nonisolated(unsafe) static var hasStarted = false
}

/// iPhone tarafı: Apple Watch'a özet gönderir, Watch'tan gelen komutları işler.
///
/// Watch veritabanına doğrudan erişmez; tüm yazmalar burada, oturum açmış
/// kullanıcının `AppSession`'ı üzerinden yapılır. Komut geldiğinde oturum henüz
/// hazır değilse (uygulama arka planda uyandırıldıysa) komut diske yazılır ve
/// oturum bağlandığında işlenir.
@MainActor
final class WatchSyncService: NSObject {

    static let shared = WatchSyncService()

    private weak var session: AppSession?
    private var settings: AppSettings?
    /// Verilen para birimine (`nil`: varsayılan ana para birimi) çeviren dönüştürücü.
    private var converterProvider: ((Currency?) -> CurrencyConverter)?

    private let defaults = UserDefaults.standard
    private enum Keys {
        static let pending = "watch.pendingCommands"
        static let processed = "watch.processedCommandIDs"
    }

    private override init() {
        super.init()
    }

    private var isActivated = false

    /// Uygulama açılışında çağrılır; birden çok çağrı güvenlidir.
    ///
    /// WatchConnectivity etkinken uygulama askıya alınırsa sistem, bağlantının tuttuğu
    /// dosya kilidi yüzünden süreci sonlandırır. Siri/Kestirmeler eylemi kullanıcıdan
    /// değer beklerken uygulama askıya alındığı için bu, eylemin yarıda kalması demektir.
    ///
    /// Bu yüzden arka plan açılışlarında etkinleştirme kısa bir süre ertelenir: bu arada
    /// bir eylem başladıysa (`IntentActivity`) bağlantı bu açılışta kurulmaz; başlamadıysa
    /// (ör. uygulamayı Watch uyandırdıysa) kurulur ve Watch'tan gelen içerik işlenir.
    /// Ön plan açılışlarında hemen kurulur.
    func activate() {
        guard !isActivated, WCSession.isSupported() else { return }

        guard UIApplication.shared.applicationState == .background else {
            performActivation()
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self, !self.isActivated else { return }
            if IntentActivity.hasStarted, UIApplication.shared.applicationState != .active {
                return // Uygulama öne gelince `applicationDidBecomeActive` kurar.
            }
            self.performActivation()
        }
    }

    /// Uygulama öne geldiğinde çağrılır.
    func applicationDidBecomeActive() {
        activate()
    }

    private func performActivation() {
        guard !isActivated else { return }
        isActivated = true
        let wcSession = WCSession.default
        wcSession.delegate = self
        wcSession.activate()
    }

    /// Oturum açıldığında/kapandığında çağrılır. `nil` oturum kapalı demektir.
    func attach(
        session: AppSession?,
        settings: AppSettings,
        converter: @escaping (Currency?) -> CurrencyConverter
    ) {
        self.session = session
        self.settings = settings
        self.converterProvider = converter

        if session == nil {
            // Oturum kapandı: bekleyen Watch komutları başka bir hesaba yazılmasın.
            defaults.removeObject(forKey: Keys.pending)
        } else {
            processPendingCommands()
        }
        pushSnapshot()
    }

    /// Güncel özeti Watch'a ve iPhone widget'larına gönderir. Veri değiştikçe çağrılır.
    func pushSnapshot() {
        publishWidgetSnapshot()
        guard WCSession.isSupported() else { return }
        let wcSession = WCSession.default
        guard wcSession.activationState == .activated,
              wcSession.isPaired,
              wcSession.isWatchAppInstalled
        else { return }

        let snapshot = makeSnapshot()
        guard let data = try? JSONEncoder.watchSync.encode(snapshot) else { return }
        let payload = [WatchSyncKey.snapshot: data]
        try? wcSession.updateApplicationContext(payload)

        // Kadranda komplikasyon varsa Watch uygulamasını arka planda uyandırarak
        // komplikasyonu tazele. Günlük bütçe sınırlı; yalnızca görünen değer değiştiyse.
        let content = ComplicationContent(snapshot)
        if wcSession.isComplicationEnabled,
           content != lastComplicationContent,
           wcSession.remainingComplicationUserInfoTransfers > 0 {
            wcSession.transferCurrentComplicationUserInfo(payload)
            lastComplicationContent = content
        }
    }

    private var lastComplicationContent: ComplicationContent?
    private var lastWidgetSnapshot: WatchSnapshot?

    /// iPhone ana ekran / kilit ekranı widget'ları aynı özeti App Group'tan okur.
    /// Yalnızca içerik değiştiyse widget'lar yenilenir.
    private func publishWidgetSnapshot() {
        var snapshot = makeSnapshot()
        snapshot.generatedAt = lastWidgetSnapshot?.generatedAt ?? snapshot.generatedAt
        guard snapshot != lastWidgetSnapshot else { return }
        snapshot.generatedAt = .now
        lastWidgetSnapshot = snapshot
        SharedSnapshotStore.save(snapshot)
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: - Özet

    private func makeSnapshot() -> WatchSnapshot {
        guard let session, let settings, let converterProvider else {
            return .signedOut
        }

        let range = PeriodRange.make(period: .month, offset: 0)
        let today = PeriodRange.make(period: .today, offset: 0)
        var filter = TransactionFilter()
        filter.dateRange = range.start ... range.end

        let fallbackIcon = "questionmark.circle"
        let fallbackColor = "#889096"

        // Profil sayısı azdır; her birinin özeti ayrı hazırlanır.
        let profiles = session.profiles.map { profile -> WatchProfile in
            let scope = session.scope(for: profile.id)
            let converter = converterProvider(profile.mainCurrency)
            let builder = ReportBuilder(converter: converter)
            let items = session.fetchTransactions(filter, in: scope)
            let summary = builder.summary(for: items)
            let todaySummary = builder.summary(for: items.filter { today.contains($0.date) })

            let upcoming = session.upcomingPlannedPayments(within: 30, in: scope).prefix(8).map { payment in
                let category = session.category(id: payment.categoryID)
                return WatchPlannedPayment(
                    id: payment.id,
                    title: payment.title,
                    amount: payment.amount,
                    currencyCode: payment.currency.code,
                    dueDate: payment.dueDate,
                    iconName: category?.iconName ?? "calendar",
                    colorHex: category?.colorHex ?? fallbackColor
                )
            }

            let recent = items.sorted { $0.date > $1.date }.prefix(8).map { item in
                let category = session.category(id: item.categoryID)
                return WatchTransaction(
                    id: item.id,
                    title: category?.name ?? L10n.text("Silinmiş kategori"),
                    amount: item.amount,
                    currencyCode: item.currency.code,
                    isIncome: item.type == .income,
                    date: item.date,
                    iconName: category?.iconName ?? fallbackIcon,
                    colorHex: category?.colorHex ?? fallbackColor
                )
            }

            return WatchProfile(
                id: profile.id,
                name: profile.name,
                currencyCode: converter.mainCurrency.code,
                income: summary.income,
                expense: summary.expense,
                todayIncome: todaySummary.income,
                todayExpense: todaySummary.expense,
                upcoming: Array(upcoming),
                recent: Array(recent)
            )
        }

        let categories = session.categories.map { category in
            WatchCategory(
                id: category.id,
                name: category.name,
                iconName: category.iconName,
                colorHex: category.colorHex,
                isIncome: category.type == .income
            )
        }

        return WatchSnapshot(
            isSignedIn: true,
            generatedAt: .now,
            currencyCode: settings.mainCurrency.code,
            entryCurrencyCode: settings.defaultEntryCurrency.code,
            periodTitle: range.title,
            activeProfileID: session.activeProfileID,
            profiles: profiles,
            categories: categories
        )
    }

    // MARK: - Komutlar

    fileprivate func receive(_ data: Data) {
        guard let command = try? JSONDecoder.watchSync.decode(WatchCommand.self, from: data) else { return }
        guard !processedIDs.contains(command.id) else { return }

        if session != nil {
            apply(command)
            pushSnapshot()
        } else {
            var pending = defaults.array(forKey: Keys.pending) as? [Data] ?? []
            pending.append(data)
            defaults.set(pending, forKey: Keys.pending)
        }
    }

    private func processPendingCommands() {
        let pending = defaults.array(forKey: Keys.pending) as? [Data] ?? []
        defaults.removeObject(forKey: Keys.pending)
        for data in pending {
            guard let command = try? JSONDecoder.watchSync.decode(WatchCommand.self, from: data),
                  !processedIDs.contains(command.id)
            else { continue }
            apply(command)
        }
    }

    private func apply(_ command: WatchCommand) {
        guard let session, let settings else { return }

        switch command.action {
        case let .addTransaction(isIncome, amount, categoryID, date, profileID):
            // Profil bu arada silinmişse kayıt etkin profile yazılır.
            let target = session.profiles.contains { $0.id == profileID } ? profileID : nil
            let draft = TransactionDraft(
                amount: amount,
                date: date,
                type: isIncome ? .income : .expense,
                currency: settings.defaultEntryCurrency,
                paymentMethod: .cash,
                categoryID: categoryID,
                note: "",
                profileID: target
            )
            session.saveTransaction(draft)

        case let .markPlannedPaymentPaid(paymentID):
            session.markPlannedPaymentPaid(id: paymentID)

        case let .switchProfile(profileID):
            session.selectProfile(id: profileID)
        }

        markProcessed(command.id)
    }

    /// Son işlenen komut kimlikleri — mesaj ile kuyruk aynı komutu iki kez getirirse
    /// kayıt çiftlenmesin.
    private var processedIDs: Set<UUID> {
        let raw = defaults.stringArray(forKey: Keys.processed) ?? []
        return Set(raw.compactMap(UUID.init(uuidString:)))
    }

    private func markProcessed(_ id: UUID) {
        var raw = defaults.stringArray(forKey: Keys.processed) ?? []
        raw.append(id.uuidString)
        defaults.set(Array(raw.suffix(200)), forKey: Keys.processed)
    }
}

// MARK: - WCSessionDelegate

extension WatchSyncService: WCSessionDelegate {

    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        let isPaired = activationState == .activated && session.isPaired
        Task { @MainActor in
            WatchTip.isWatchPaired = isPaired
            self.pushSnapshot()
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        // Kullanıcı başka bir saate geçtiyse yeni saatle oturumu yeniden başlat.
        session.activate()
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        let isPaired = session.isPaired
        Task { @MainActor in
            WatchTip.isWatchPaired = isPaired
            self.pushSnapshot()
        }
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        guard let data = message[WatchSyncKey.command] as? Data else {
            replyHandler([WatchSyncKey.accepted: false])
            return
        }
        Task { @MainActor in
            self.receive(data)
            replyHandler([WatchSyncKey.accepted: true])
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let data = message[WatchSyncKey.command] as? Data else { return }
        Task { @MainActor in self.receive(data) }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        guard let data = userInfo[WatchSyncKey.command] as? Data else { return }
        Task { @MainActor in self.receive(data) }
    }
}
