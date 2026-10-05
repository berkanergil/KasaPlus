import Foundation
import UserNotifications

/// Planlanan ödeme bildirimlerinin kimlik, kategori ve aksiyon tanımları.
///
/// Üç bildirim kurulur (PRD ek isteği):
///  • Vadeden **1 hafta** önce  — bilgilendirme
///  • Vadeden **1 gün** önce    — hatırlatma
///  • **Vade günü**             — "Gidere eklensin mi?" + `Ödedim` / `Ertele` butonları
enum PlannedPaymentNotifications {

    // MARK: - Kimlikler

    static let categoryIdentifier = "PLANNED_PAYMENT"
    static let markPaidActionIdentifier = "PLANNED_PAYMENT_MARK_PAID"
    static let postponeActionIdentifier = "PLANNED_PAYMENT_POSTPONE"

    static let paymentIDKey = "plannedPaymentID"
    /// Bildirime dokunulduğunda doğru profile geçmek için.
    static let profileIDKey = "profileID"

    /// Bildirim isteği kimliği öneki — yeniden kurarken toplu silmek için.
    static let requestPrefix = "planned-payment-"

    enum Stage: String, CaseIterable {
        case week
        case day
        case due

        /// Vadeden kaç gün önce tetiklenecek?
        var daysBefore: Int {
            switch self {
            case .week: return 7
            case .day: return 1
            case .due: return 0
            }
        }
    }

    static func requestIdentifier(paymentID: UUID, stage: Stage) -> String {
        "\(requestPrefix)\(paymentID.uuidString)-\(stage.rawValue)"
    }

    static func allRequestIdentifiers(paymentID: UUID) -> [String] {
        Stage.allCases.map { requestIdentifier(paymentID: paymentID, stage: $0) }
    }

    // MARK: - Bildirim kategorisi (aksiyon butonları)

    static var category: UNNotificationCategory {
        let markPaid = UNNotificationAction(
            identifier: markPaidActionIdentifier,
            title: L10n.text("Ödedim"),
            options: []
        )
        // Erteleme için tarih seçtirmemiz gerekiyor → uygulamayı öne getir.
        let postpone = UNNotificationAction(
            identifier: postponeActionIdentifier,
            title: L10n.text("Ertele"),
            options: [.foreground]
        )

        return UNNotificationCategory(
            identifier: categoryIdentifier,
            actions: [markPaid, postpone],
            intentIdentifiers: [],
            options: [.customDismissAction]
        )
    }

    // MARK: - Metinler

    /// Birden çok profil varken başlık profil adını taşır: "Bugün ödeme günü: İş · Kira".
    static func title(for stage: Stage, payment: PlannedPayment, profileName: String? = nil) -> String {
        let name = profileName.map { "\($0) · \(payment.title)" } ?? payment.title
        switch stage {
        case .week: return L10n.format("Yaklaşan ödeme: %@", name)
        case .day: return L10n.format("Yarın ödeme günü: %@", name)
        case .due: return L10n.format("Bugün ödeme günü: %@", name)
        }
    }

    static func body(for stage: Stage, payment: PlannedPayment, categoryName: String?) -> String {
        let amount = Formatters.money(payment.amount, currency: payment.currency)
        let dateText = Formatters.dayHeader.string(from: payment.dueDate)
        let categorySuffix = categoryName.map { " · \($0)" } ?? ""

        switch stage {
        case .week:
            return L10n.format("%@%@ — vade %@.", amount, categorySuffix, dateText)
        case .day:
            return L10n.format("%@%@ — ödeme yarın yapılmalı.", amount, categorySuffix)
        case .due:
            return L10n.format("%@%@ — bu tutar giderlere eklensin mi?", amount, categorySuffix)
        }
    }
}
