import Foundation
import Observation
import WatchConnectivity
import WidgetKit

/// Watch tarafı: iPhone'dan gelen özeti tutar ve kullanıcı işlemlerini iPhone'a iletir.
///
/// Son özet diske yazılır; iPhone uzaktayken de gösterilir. Gönderilen işlemler
/// ekranda hemen yansıtılır (iyimser güncelleme); iPhone işleyince gelen yeni
/// özet bunun yerini alır.
@MainActor
@Observable
final class WatchStore: NSObject {

    static let shared = WatchStore()

    private(set) var snapshot: WatchSnapshot?
    /// iPhone'a henüz ulaşmamış işlem sayısı.
    private(set) var queuedCount = 0

    private override init() {
        super.init()
        snapshot = SharedSnapshotStore.load()
    }

    func activate() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    func categories(isIncome: Bool) -> [WatchCategory] {
        snapshot?.categories.filter { $0.isIncome == isIncome } ?? []
    }

    // MARK: - İşlemler

    /// Kayıt etkin profile eklenir.
    func addTransaction(isIncome: Bool, amount: Double, category: WatchCategory) {
        let command = WatchCommand(
            action: .addTransaction(
                isIncome: isIncome,
                amount: amount,
                categoryID: category.id,
                date: .now,
                profileID: snapshot?.activeProfile?.id
            )
        )
        send(command)

        guard var updated = snapshot else { return }
        let entryCurrency = updated.entryCurrencyCode
        // Toplamlar ana para biriminde; kayıt başka birimdeyse kuru iPhone bilir.
        let countsInTotals = entryCurrency == updated.activeCurrencyCode
        let item = WatchTransaction(
            id: command.id,
            title: category.name,
            amount: amount,
            currencyCode: entryCurrency,
            isIncome: isIncome,
            date: .now,
            iconName: category.iconName,
            colorHex: category.colorHex
        )
        updated.updateActiveProfile { profile in
            if countsInTotals {
                if isIncome {
                    profile.income += amount
                    profile.todayIncome += amount
                } else {
                    profile.expense += amount
                    profile.todayExpense += amount
                }
            }
            profile.recent.insert(item, at: 0)
        }
        apply(updated)
    }

    func markPaid(_ payment: WatchPlannedPayment) {
        send(WatchCommand(action: .markPlannedPaymentPaid(paymentID: payment.id)))

        guard var updated = snapshot else { return }
        let countsInTotals = payment.currencyCode == updated.activeCurrencyCode
        updated.updateActiveProfile { profile in
            profile.upcoming.removeAll { $0.id == payment.id }
            if countsInTotals {
                profile.expense += payment.amount
                profile.todayExpense += payment.amount
            }
        }
        apply(updated)
    }

    /// Profil hemen değişir (her profilin özeti zaten Watch'ta); seçim iPhone'a da iletilir.
    func selectProfile(id: UUID) {
        guard var updated = snapshot, updated.activeProfile?.id != id else { return }
        updated.activeProfileID = id
        apply(updated)
        send(WatchCommand(action: .switchProfile(profileID: id)))
    }

    // MARK: - Gönderim

    /// iPhone erişilebilirse anında mesaj (iPhone uygulamasını arka planda uyandırır),
    /// değilse kuyruk. Mesaj başarısız olursa da kuyruğa düşer; iPhone aynı komutu
    /// kimliğinden tanıyıp iki kez işlemez.
    private func send(_ command: WatchCommand) {
        guard let data = try? JSONEncoder.watchSync.encode(command) else { return }
        let payload = [WatchSyncKey.command: data]
        let session = WCSession.default

        guard session.activationState == .activated else {
            enqueue(payload)
            return
        }

        if session.isReachable {
            // Yanıt beklenir: iPhone komutu işlediğini ancak böyle bildirebilir.
            session.sendMessage(payload, replyHandler: { _ in }) { _ in
                Task { @MainActor in self.enqueue(payload) }
            }
        } else {
            enqueue(payload)
        }
    }

    private func enqueue(_ payload: [String: Any]) {
        WCSession.default.transferUserInfo(payload)
        refreshQueuedCount()
    }

    private func refreshQueuedCount() {
        queuedCount = WCSession.default.outstandingUserInfoTransfers.count
    }

    private func apply(_ newSnapshot: WatchSnapshot) {
        let complicationChanged = snapshot.map { ComplicationContent($0) } != ComplicationContent(newSnapshot)
        snapshot = newSnapshot
        SharedSnapshotStore.save(newSnapshot)
        // Komplikasyon bütçesi sınırlı: yalnızca kadranda görünen değer değiştiyse yenile.
        if complicationChanged {
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    /// Yeni özet ya da komplikasyon aktarımı (`snapshot` anahtarı taşıyan sözlük).
    fileprivate func receive(context: [String: Any]) {
        guard let data = context[WatchSyncKey.snapshot] as? Data,
              let decoded = try? JSONDecoder.watchSync.decode(WatchSnapshot.self, from: data)
        else { return }
        apply(decoded)
        refreshQueuedCount()
    }
}

// MARK: - WCSessionDelegate

extension WatchStore: WCSessionDelegate {

    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        let context = session.receivedApplicationContext
        Task { @MainActor in
            self.receive(context: context)
            self.refreshQueuedCount()
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        Task { @MainActor in self.receive(context: applicationContext) }
    }

    /// iPhone'un `transferCurrentComplicationUserInfo` ile gönderdiği özet; kadranda
    /// komplikasyon varken Watch uygulaması arka planda uyandırılarak alınır.
    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        Task { @MainActor in self.receive(context: userInfo) }
    }

    nonisolated func session(
        _ session: WCSession,
        didFinish userInfoTransfer: WCSessionUserInfoTransfer,
        error: Error?
    ) {
        Task { @MainActor in self.refreshQueuedCount() }
    }
}
