import Foundation
import Observation
import UserNotifications

/// Yerel bildirim izni ve planlanan ödeme hatırlatmalarının kurulumu.
///
/// Tüm bildirimler **yereldir** — sunucu veya push sertifikası gerekmez.
@MainActor
@Observable
final class NotificationService {

    private(set) var authorizationStatus: UNAuthorizationStatus = .notDetermined
    private(set) var scheduledCount: Int = 0
    /// Sıraya alınamayan (sistem sınırını aşan) ödeme sayısı.
    private(set) var skippedPaymentCount: Int = 0

    /// iOS bir uygulama için en fazla 64 bekleyen yerel bildirim tutar; haftalık
    /// özet ve bütçe bildirimlerine pay bırakılır.
    private static let maxScheduledRequests = 60

    @ObservationIgnored private let center = UNUserNotificationCenter.current()

    var isAuthorized: Bool {
        authorizationStatus == .authorized || authorizationStatus == .provisional
    }

    // MARK: - İzin

    func refreshAuthorizationStatus() async {
        let settings = await center.notificationSettings()
        authorizationStatus = settings.authorizationStatus
        #if DEBUG
        // Ekran görüntülerinde izin istemleri görünmesin (simülatörde izin
        // dokunmadan verilemiyor).
        if ScreenshotSeeder.isRequested { authorizationStatus = .authorized }
        #endif
    }

    /// İlk planlanan ödeme kaydedilirken veya ayarlardan çağrılır.
    @discardableResult
    func requestAuthorizationIfNeeded() async -> Bool {
        await refreshAuthorizationStatus()
        if isAuthorized { return true }
        guard authorizationStatus == .notDetermined else { return false }

        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            await refreshAuthorizationStatus()
            return granted
        } catch {
            await refreshAuthorizationStatus()
            return false
        }
    }

    // MARK: - Planlanan ödeme hatırlatmaları

    /// Verilen planlanan ödemeler için tüm hatırlatmaları **baştan** kurar.
    /// Önce mevcut "planned-payment-" istekleri temizlenir; böylece silinen veya
    /// ertelenen kayıtların eski bildirimleri kalmaz.
    /// `profileName` birden çok profil varken profil adını döner (başlıkta "İş · Kira").
    func reschedule(
        payments: [PlannedPayment],
        categoryName: @escaping (UUID) -> String?,
        profileName: @escaping (UUID?) -> String? = { _ in nil },
        fallbackProfileID: UUID? = nil
    ) async {
        await refreshAuthorizationStatus()

        let pending = await center.pendingNotificationRequests()
        let staleIdentifiers = pending
            .map(\.identifier)
            .filter { $0.hasPrefix(PlannedPaymentNotifications.requestPrefix) }
        if !staleIdentifiers.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: staleIdentifiers)
        }

        guard isAuthorized else {
            scheduledCount = 0
            skippedPaymentCount = 0
            return
        }

        let now = Date()
        let calendar = Calendar.turkish

        // Her ödemenin seçtiği hatırlatma zamanları ve vade sonrası yinelemeleri
        // tek listede toplanır; en yakın olanlar sistem sınırına kadar kurulur.
        struct Planned {
            let payment: PlannedPayment
            let stage: PlannedPaymentNotifications.Stage
            let fireDate: Date
        }
        var plans: [Planned] = []
        let eligible = payments.filter { $0.status == .pending && $0.reminderEnabled && !$0.isRemoved }
        for payment in eligible {
            for offset in payment.reminderOffsets {
                let fireDate = payment.dueDate.addingTimeInterval(TimeInterval(-offset.rawValue * 60))
                if fireDate > now { plans.append(Planned(payment: payment, stage: .before(offset), fireDate: fireDate)) }
            }
            if let interval = payment.reminderRepeat.interval {
                for index in 1...interval.count {
                    let fireDate = payment.dueDate.addingTimeInterval(TimeInterval(index * interval.minutes * 60))
                    if fireDate > now { plans.append(Planned(payment: payment, stage: .repeatAfterDue(index), fireDate: fireDate)) }
                }
            }
        }
        plans.sort { $0.fireDate < $1.fireDate }
        let scheduling = plans.prefix(Self.maxScheduledRequests)
        let scheduledPayments = Set(scheduling.map(\.payment.id))
        skippedPaymentCount = Set(plans.map(\.payment.id)).subtracting(scheduledPayments).count

        var scheduled = 0
        for plan in scheduling {
            let payment = plan.payment
            let content = UNMutableNotificationContent()
            content.title = PlannedPaymentNotifications.title(for: plan.stage, payment: payment, profileName: profileName(payment.profileID))
            content.body = PlannedPaymentNotifications.body(for: plan.stage, payment: payment, categoryName: categoryName(payment.categoryID))
            content.sound = .default
            var userInfo = [PlannedPaymentNotifications.paymentIDKey: payment.id.uuidString]
            // Profili atanmamış eski kayıtlar ilk profile aittir.
            if let profileID = payment.profileID ?? fallbackProfileID {
                userInfo[PlannedPaymentNotifications.profileIDKey] = profileID.uuidString
            }
            content.userInfo = userInfo
            if plan.stage.showsActions {
                content.categoryIdentifier = PlannedPaymentNotifications.categoryIdentifier
            }

            let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: plan.fireDate)
            let request = UNNotificationRequest(
                identifier: PlannedPaymentNotifications.requestIdentifier(paymentID: payment.id, stage: plan.stage),
                content: content,
                trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            )
            do {
                try await center.add(request)
                scheduled += 1
            } catch {
                #if DEBUG
                print("[Notifications] Bildirim kurulamadı: \(error.localizedDescription)")
                #endif
            }
        }

        scheduledCount = scheduled
    }

    /// Tek bir ödemenin bildirimlerini kaldırır (ödendi / silindi).
    func cancel(paymentID: UUID) {
        let prefix = PlannedPaymentNotifications.identifierPrefix(paymentID: paymentID)
        let center = center
        Task {
            let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
            center.removePendingNotificationRequests(withIdentifiers: pending)
            let delivered = await center.deliveredNotifications().map(\.request.identifier).filter { $0.hasPrefix(prefix) }
            center.removeDeliveredNotifications(withIdentifiers: delivered)
        }
    }

    func cancelAll() {
        center.removeAllPendingNotificationRequests()
        scheduledCount = 0
        skippedPaymentCount = 0
    }
}
