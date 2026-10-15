import CloudKit
import CoreData
import Foundation
import Observation
import SwiftData

/// iCloud yedeğinin cihazdaki verilerle eşit olup olmadığını izler.
///
/// SwiftData, iCloud eşitlemesini arka planda `NSPersistentCloudKitContainer`
/// ile yapar ve her içe/dışa aktarımda bir olay yayınlar. Burada bu olaylar ve
/// cihazdaki son kayıt zamanı karşılaştırılır:
/// - Son yerel değişiklikten sonra başlayıp başarıyla biten bir gönderim varsa → eşit.
/// - Yerel değişiklik henüz gönderilmediyse → eşitlenmedi.
/// - Son gönderim ya da alım hata verdiyse → hata.
///
/// Zamanlar `UserDefaults`'ta tutulur; uygulama yeniden açıldığında da durum bilinir.
@MainActor
@Observable
final class CloudSyncMonitor {

    static let shared = CloudSyncMonitor()
    static let containerIdentifier = "iCloud.com.berkanergil.kasaplus"

    enum Status: Equatable {
        /// Henüz bir olay gelmedi.
        case checking
        /// Bu cihazda iCloud'a giriş yapılmamış ya da Kasa+ için iCloud kapalı.
        case noAccount
        /// Depo bu oturumda eşitlemesiz açıldı (bkz. `PersistenceController`).
        case disabled
        case syncing
        /// Cihazda iCloud'a gönderilmemiş değişiklik var.
        case pending
        case synced(Date)
        case failed(String)
    }

    private(set) var status: Status = .checking

    /// Kullanıcının dikkat etmesi gereken durumlar (Ayarlar sekmesinde rozet).
    var needsAttention: Bool {
        switch status {
        case .noAccount, .disabled, .failed: return true
        default: return false
        }
    }

    /// "Eşitle" düğmesi gösterilsin mi?
    var canRequestSync: Bool {
        switch status {
        case .pending, .failed, .checking: return true
        default: return false
        }
    }

    @ObservationIgnored private var accountAvailable: Bool?
    @ObservationIgnored private var inFlight = Set<UUID>()
    @ObservationIgnored private var lastError: String?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private var manualSyncTask: Task<Void, Never>?

    private enum Keys {
        static let lastLocalChange = "cloudSync.lastLocalChange"
        static let lastExportStart = "cloudSync.lastExportStart"
        static let lastSuccess = "cloudSync.lastSuccess"
    }

    private var lastLocalChange: Date? {
        get { defaults.object(forKey: Keys.lastLocalChange) as? Date }
        set { defaults.set(newValue, forKey: Keys.lastLocalChange) }
    }
    /// Başarıyla biten son gönderimin başlangıcı.
    private var lastExportStart: Date? {
        get { defaults.object(forKey: Keys.lastExportStart) as? Date }
        set { defaults.set(newValue, forKey: Keys.lastExportStart) }
    }
    /// Başarıyla biten son içe/dışa aktarımın bitişi (kullanıcıya gösterilir).
    private var lastSuccess: Date? {
        get { defaults.object(forKey: Keys.lastSuccess) as? Date }
        set { defaults.set(newValue, forKey: Keys.lastSuccess) }
    }

    private init() {}

    /// Uygulama açılışında bir kez çağrılır.
    func start() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default

        observers.append(center.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let event = notification.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                as? NSPersistentCloudKitContainer.Event else { return }
            let snapshot = EventSnapshot(event)
            MainActor.assumeIsolated { self?.handle(snapshot) }
        })

        // Cihazda yapılan her kayıt (iCloud'dan gelenler bu bildirimi tetiklemez).
        observers.append(center.addObserver(
            forName: ModelContext.didSave,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.noteLocalChange() }
        })

        observers.append(center.addObserver(
            forName: .CKAccountChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshAccountStatus() }
        })

        refreshAccountStatus()
        evaluate()
    }

    func refreshAccountStatus() {
        Task {
            let status = try? await CKContainer(identifier: Self.containerIdentifier).accountStatus()
            accountAvailable = status == .available
            evaluate()
        }
    }

    /// "Eşitle" düğmesi. SwiftData eşitlemeyi kendisi zamanlar; bekleyen
    /// değişikliklerin gönderilmesi için deponun bir kayıt alması yeterlidir.
    /// Bunun için etkin profilin yalnızca "güncellenme" zamanı yenilenir;
    /// başka hiçbir alana dokunulmaz.
    func requestSync(session: AppSession?) {
        refreshAccountStatus()
        guard PersistenceController.isCloudSyncEnabled else { return }
        session?.touchActiveProfileForSync()
        status = .syncing
        manualSyncTask?.cancel()
        manualSyncTask = Task {
            // Olay gelmezse bir süre sonra son bilinen duruma dön.
            try? await Task.sleep(for: .seconds(30))
            guard !Task.isCancelled else { return }
            evaluate()
        }
    }

    private func noteLocalChange() {
        lastLocalChange = .now
        evaluate()
    }

    private struct EventSnapshot {
        let id: UUID
        let isExport: Bool
        let isSetup: Bool
        let startDate: Date
        let endDate: Date?
        let succeeded: Bool
        let errorMessage: String?

        init(_ event: NSPersistentCloudKitContainer.Event) {
            id = event.identifier
            isExport = event.type == .export
            isSetup = event.type == .setup
            startDate = event.startDate
            endDate = event.endDate
            succeeded = event.succeeded
            errorMessage = event.error.map(CloudSyncMonitor.describe)
        }
    }

    private func handle(_ event: EventSnapshot) {
        guard let endDate = event.endDate else {
            inFlight.insert(event.id)
            evaluate()
            return
        }
        inFlight.remove(event.id)
        if event.succeeded {
            lastError = nil
            if !event.isSetup { lastSuccess = endDate }
            if event.isExport { lastExportStart = event.startDate }
            manualSyncTask?.cancel()
        } else {
            lastError = event.errorMessage
        }
        evaluate()
    }

    private func evaluate() {
        #if DEBUG
        if ScreenshotSeeder.isRequested {
            status = .synced(.now)
            return
        }
        #endif
        if !PersistenceController.isCloudSyncEnabled {
            status = .disabled
        } else if accountAvailable == false {
            status = .noAccount
        } else if !inFlight.isEmpty {
            status = .syncing
        } else if let lastError {
            status = .failed(lastError)
        } else if let lastLocalChange, lastLocalChange > (lastExportStart ?? .distantPast) {
            // Gönderim kayıttan hemen sonra başlar; birkaç saniye "eşitlenmedi" görünebilir.
            status = .pending
        } else if let lastSuccess {
            status = .synced(lastSuccess)
        } else {
            status = .checking
        }
    }

    nonisolated private static func describe(_ error: Error) -> String {
        if let ckError = error as? CKError {
            switch ckError.code {
            case .quotaExceeded:
                return L10n.text("iCloud depolama alanı dolu.")
            case .networkUnavailable, .networkFailure:
                return L10n.text("İnternet bağlantısı yok.")
            case .notAuthenticated:
                return L10n.text("iCloud'a giriş yapılmamış.")
            default:
                break
            }
        }
        return L10n.text("iCloud ile eşitlenemedi.")
    }
}
