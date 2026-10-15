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

    /// Tek bir hatırlatmanın türü.
    enum Stage: Equatable {
        /// Vadeden önce (dakika). 0: vade anı.
        case before(ReminderOffset)
        /// Vade geçtikten sonraki yineleme (kaçıncı).
        case repeatAfterDue(Int)

        /// Ödedim / Ertele düğmeleri vade anında ve sonrasında gösterilir.
        var showsActions: Bool {
            switch self {
            case .before(let offset): return offset == .atDue
            case .repeatAfterDue: return true
            }
        }

        var identifierSuffix: String {
            switch self {
            case .before(let offset): return "o\(offset.rawValue)"
            case .repeatAfterDue(let index): return "r\(index)"
            }
        }
    }

    static func requestIdentifier(paymentID: UUID, stage: Stage) -> String {
        "\(requestPrefix)\(paymentID.uuidString)-\(stage.identifierSuffix)"
    }

    /// Bir ödemenin tüm bildirim kimliklerinin ortak öneki.
    static func identifierPrefix(paymentID: UUID) -> String {
        "\(requestPrefix)\(paymentID.uuidString)-"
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
        case .before(.atDue): return L10n.format("Bugün ödeme günü: %@", name)
        case .before(.oneDay): return L10n.format("Yarın ödeme günü: %@", name)
        case .before: return L10n.format("Yaklaşan ödeme: %@", name)
        case .repeatAfterDue: return L10n.format("Ödeme bekliyor: %@", name)
        }
    }

    static func body(for stage: Stage, payment: PlannedPayment, categoryName: String?) -> String {
        let amount = Formatters.money(payment.amount, currency: payment.currency)
        let categorySuffix = categoryName.map { " · \($0)" } ?? ""

        switch stage {
        case .before(.atDue), .repeatAfterDue:
            return L10n.format("%@%@ — bu tutar giderlere eklensin mi?", amount, categorySuffix)
        case .before(.oneDay):
            return L10n.format("%@%@ — ödeme yarın yapılmalı.", amount, categorySuffix)
        case .before:
            return L10n.format("%@%@ — vade %@.", amount, categorySuffix, Formatters.dateTime.string(from: payment.dueDate))
        }
    }
}
