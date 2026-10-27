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
/// - Son yerel değişiklikten sonra başarıyla biten bir gönderim varsa → eşit.
/// - Yerel değişiklik henüz gönderilmediyse → eşitlenmedi.
/// - Son gönderim ya da alım hata verdiyse → hata.
///
/// Zamanlar `UserDefaults`'ta tutulur; uygulama yeniden açıldığında da durum bilinir.
///
/// Eşitleme kendiliğindendir: SwiftData her kayıttan sonra gönderimi kendisi başlatır.
/// Yine de bir değişiklik bir süre gönderilmeden kalırsa (ör. gönderim sırasında
/// yapılan kayıt) izleyici eşitlemeyi kendisi yeniden tetikler; kullanıcının
/// "Eşitle"ye basması gerekmez.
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
    @ObservationIgnored private var autoSyncTask: Task<Void, Never>?
    /// Otomatik yeniden tetikleme için (bkz. `scheduleAutoSyncIfNeeded`).
    @ObservationIgnored weak var session: AppSession?
    @ObservationIgnored private var lastAutoSync: Date?

    private enum Keys {
        static let lastLocalChange = "cloudSync.lastLocalChange"
        static let lastExportEnd = "cloudSync.lastExportEnd"
        static let lastSuccess = "cloudSync.lastSuccess"
    }

    private var lastLocalChange: Date? {
        get { defaults.object(forKey: Keys.lastLocalChange) as? Date }
        set { defaults.set(newValue, forKey: Keys.lastLocalChange) }
    }
    /// Başarıyla biten son gönderimin bitişi.
    private var lastExportEnd: Date? {
        get { defaults.object(forKey: Keys.lastExportEnd) as? Date }
        set { defaults.set(newValue, forKey: Keys.lastExportEnd) }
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
        // Zaman kaydın yapıldığı anda alınır: bildirim ana kuyruğa sonradan
        // ulaştığında gönderim çoktan başlamış olabilir; o anın zamanı alınırsa
        // biten gönderim değişikliği kapsamıyor sanılır ve durum "Eşitlenmedi"de kalırdı.
        observers.append(center.addObserver(
            forName: ModelContext.didSave,
            object: nil,
            queue: nil
        ) { [weak self] notification in
            // Değişiklik içermeyen kayıtlar (ör. boş `save()`) gönderim başlatmaz;
            // sayılsalardı durum hiç gelmeyecek bir gönderimi bekleyip "Eşitlenmedi"de kalırdı.
            guard Self.containsChanges(notification) else { return }
            let savedAt = Date()
            Task { @MainActor in self?.noteLocalChange(at: savedAt) }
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
        (session ?? self.session)?.touchActiveProfileForSync()
        status = .syncing
        manualSyncTask?.cancel()
        manualSyncTask = Task {
            // Olay gelmezse bir süre sonra son bilinen duruma dön.
            try? await Task.sleep(for: .seconds(30))
            guard !Task.isCancelled else { return }
            evaluate()
        }
    }

    private func noteLocalChange(at date: Date) {
        lastLocalChange = max(date, lastLocalChange ?? .distantPast)
        evaluate()
    }

    /// Uygulama öne geldiğinde: gönderilmemiş değişiklik varsa hemen dene.
    func appDidBecomeActive() {
        refreshAccountStatus()
        if status == .pending { autoSync() }
    }

    /// Değişiklik 20 sn içinde gönderilmediyse eşitlemeyi kendiliğinden yeniden
    /// tetikler. Dakikada en fazla bir kez; hata ya da hesap yoksa denenmez.
    private func scheduleAutoSyncIfNeeded() {
        guard status == .pending else {
            autoSyncTask?.cancel()
            autoSyncTask = nil
            return
        }
        guard autoSyncTask == nil else { return }
        autoSyncTask = Task {
            try? await Task.sleep(for: .seconds(20))
            autoSyncTask = nil
            guard !Task.isCancelled, status == .pending else { return }
            autoSync()
        }
    }

    private func autoSync() {
        // Dakika dolmadıysa vazgeçmek yerine kalan süre kadar ertele; aksi halde
        // başka bir olay gelmedikçe durum "Eşitlenmedi"de takılı kalıyordu.
        if let lastAutoSync {
            let remaining = 60 - Date.now.timeIntervalSince(lastAutoSync)
            if remaining > 0 {
                autoSyncTask?.cancel()
                autoSyncTask = Task {
                    try? await Task.sleep(for: .seconds(remaining))
                    autoSyncTask = nil
                    guard !Task.isCancelled, status == .pending else { return }
                    autoSync()
                }
                return
            }
        }
        lastAutoSync = .now
        requestSync(session: nil)
    }

    nonisolated private static func containsChanges(_ notification: Notification) -> Bool {
        guard let info = notification.userInfo else { return true }
        let keys: [ModelContext.NotificationKey] = [.insertedIdentifiers, .updatedIdentifiers, .deletedIdentifiers]
        return keys.contains { key in
            guard let ids = info[key.rawValue] as? [PersistentIdentifier] else { return false }
            return !ids.isEmpty
        }
    }

    private struct EventSnapshot {
        let id: UUID
        let isExport: Bool
        let isSetup: Bool
        let startDate: Date
        let endDate: Date?
        let succeeded: Bool
        let errorMessage: String?
        /// Sistemin kendiliğinden toparladığı hata (bkz. `isTransient`).
        let isTransient: Bool

        init(_ event: NSPersistentCloudKitContainer.Event) {
            id = event.identifier
            isExport = event.type == .export
            isSetup = event.type == .setup
            startDate = event.startDate
            endDate = event.endDate
            succeeded = event.succeeded
            errorMessage = event.error.map(CloudSyncMonitor.describe)
            isTransient = event.error.map(CloudSyncMonitor.isTransient) ?? false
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
            if event.isExport { lastExportEnd = endDate }
            manualSyncTask?.cancel()
        } else if event.isTransient {
            // Bölge henüz yok / silinmiş, sunucu meşgul vb.: NSPersistentCloudKitContainer
            // bölgeyi yeniden kurar ve kendisi yeniden dener. Kullanıcıya hata gösterilmez;
            // gönderilmemiş değişiklik varsa durum "Eşitlenmedi" kalır ve yeniden denenir.
            lastError = nil
        } else {
            lastError = event.errorMessage
        }
        evaluate()
    }

    private func evaluate() {
        #if DEBUG
        if ScreenshotSeeder.isRequested {
            // Durum çubuğundaki 09:41 ile aynı saat.
            status = .synced(Calendar.current.date(bySettingHour: 9, minute: 41, second: 0, of: .now) ?? .now)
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
        } else if let lastLocalChange, lastLocalChange > (lastExportEnd ?? .distantPast) {
            // Gönderim kayıttan hemen sonra başlar; birkaç saniye "eşitlenmedi" görünebilir.
            status = .pending
        } else if let lastSuccess {
            status = .synced(lastSuccess)
        } else {
            status = .checking
        }
        scheduleAutoSyncIfNeeded()
    }

    nonisolated private static func describe(_ error: Error) -> String {
        let codes = ckErrorCodes(in: error)
        if codes.contains(.quotaExceeded) {
            return L10n.text("iCloud depolama alanınız dolu. Yeni kayıtlarınız bu cihazda duruyor; iOS Ayarlar ▸ [adınız] ▸ iCloud'dan yer açtığınızda kendiliğinden gönderilir.")
        }
        if codes.contains(.notAuthenticated) {
            return L10n.text("iCloud'a giriş yapılmamış.")
        }
        if codes.contains(where: { $0 == .networkUnavailable || $0 == .networkFailure }) {
            return L10n.text("İnternet bağlantısı yok.")
        }
        return L10n.text("iCloud ile eşitlenemedi.")
    }

    /// Sistemin kendiliğinden toparladığı hatalar. Örneğin ZONE_NOT_FOUND: ilk
    /// kurulumda, yeni cihazda ya da kullanıcı iCloud verisini sildiğinde bölge
    /// henüz yoktur; kapsayıcı onu oluşturup işlemi yeniden dener.
    nonisolated private static func isTransient(_ error: Error) -> Bool {
        let transient: Set<CKError.Code> = [
            .zoneNotFound, .userDeletedZone, .changeTokenExpired, .zoneBusy,
            .serviceUnavailable, .requestRateLimited, .operationCancelled, .serverRecordChanged,
        ]
        let codes = ckErrorCodes(in: error)
        return !codes.isEmpty && codes.allSatisfy(transient.contains)
    }

    /// Hatanın kendisi, kısmi hatalar (`partialFailure`) ve alttaki hatalardaki CloudKit kodları.
    nonisolated private static func ckErrorCodes(in error: Error, depth: Int = 0) -> [CKError.Code] {
        guard depth < 4 else { return [] }
        let nsError = error as NSError
        var codes: [CKError.Code] = []
        if nsError.domain == CKError.errorDomain, let code = CKError.Code(rawValue: nsError.code) {
            if code != .partialFailure { codes.append(code) }
        }
        if let partial = nsError.userInfo[CKPartialErrorsByItemIDKey] as? [AnyHashable: Error] {
            for item in partial.values { codes += ckErrorCodes(in: item, depth: depth + 1) }
        }
        if let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? Error {
            codes += ckErrorCodes(in: underlying, depth: depth + 1)
        }
        return codes
    }
}
