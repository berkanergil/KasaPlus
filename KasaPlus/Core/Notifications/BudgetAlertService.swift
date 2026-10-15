import Foundation
import UserNotifications

/// Bütçe %80'e ve %100'e ulaştığında yerel bildirim gönderir.
///
/// Her bütçe için o ay ulaşılan en yüksek seviye UserDefaults'ta tutulur; bu
/// sayede aynı eşik için ikinci kez bildirim gelmez. Veri her değiştiğinde
/// (`RootView`) ve uygulama açılışında değerlendirilir.
@MainActor
enum BudgetAlertService {

    /// Tüm profillerin bütçelerini değerlendirir.
    /// - Parameters:
    ///   - converter: Profilin para birimine (`nil`: varsayılan) çeviren dönüştürücü.
    ///   - notify: `false` ise yalnızca mevcut seviye kaydedilir (ör. bütçe yeni
    ///     kurulduğunda, zaten aşılmış bir bütçe için bildirim gelmesin diye).
    static func evaluate(
        session: AppSession,
        converter: (Currency?) -> CurrencyConverter,
        notify: Bool = true,
        reference: Date = .now
    ) {
        let defaults = UserDefaults.standard
        let month = monthKey(reference)

        for profile in session.profiles {
            let currency = converter(profile.mainCurrency)
            let progress = session.budgetProgress(
                in: session.scope(for: profile.id),
                converter: currency,
                reference: reference
            )
            for item in progress {
                let key = "budget.alert.\(item.id.uuidString).\(month)"
                let stored = defaults.integer(forKey: key)
                let level = item.level
                guard level.rawValue > stored else { continue }
                defaults.set(level.rawValue, forKey: key)
                guard notify else { continue }
                post(
                    item,
                    categoryName: item.categoryID.map { session.categoryName(id: $0) },
                    profileName: session.profileLabel(id: profile.id),
                    currency: currency.mainCurrency
                )
            }
        }
    }

    private static func post(_ item: BudgetProgress, categoryName: String?, profileName: String?, currency: Currency) {
        let content = UNMutableNotificationContent()
        let name = categoryName ?? L10n.text("Toplam")
        let title = L10n.text("Bütçe uyarısı")
        content.title = profileName.map { "\(title) · \($0)" } ?? title
        let amounts = "\(Formatters.money(item.spent, currency: currency)) / \(Formatters.money(item.limit, currency: currency))"
        content.body = item.level == .exceeded
            ? L10n.format("%@ bütçesini aştın: %@.", name, amounts)
            : L10n.format("%@ bütçesinin %%80'ine ulaştın: %@.", name, amounts)
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: "budget-\(item.id.uuidString)-\(item.level.rawValue)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }

    private static func monthKey(_ date: Date) -> String {
        let components = Calendar.turkish.dateComponents([.year, .month], from: date)
        return "\(components.year ?? 0)-\(components.month ?? 0)"
    }
}

/// Pazar akşamı 20:00'de etkin profilin haftalık harcama özetini gönderir.
///
/// Bildirim içeriği kurulurken hesaplanır; veri her değiştiğinde yeniden
/// kurulduğu için uygulama en son kullanıldığı andaki durumu yansıtır.
@MainActor
enum WeeklySummaryScheduler {

    static let identifier = "weekly-summary"

    static func schedule(session: AppSession, settings: AppSettings, converter: CurrencyConverter, now: Date = .now) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        guard settings.weeklySummaryEnabled, let scope = session.activeScope else { return }

        let calendar = Calendar.turkish
        let thisWeek = PeriodRange.make(period: .week, offset: 0, reference: now)
        let lastWeek = PeriodRange.make(period: .week, offset: -1, reference: now)
        // Haftanın son günü (pazar) 20:00
        guard let sunday = calendar.date(byAdding: .day, value: 6, to: thisWeek.start),
              let fireDate = calendar.date(bySettingHour: 20, minute: 0, second: 0, of: sunday),
              fireDate > now
        else { return }

        let builder = ReportBuilder(converter: converter)
        func expense(_ range: PeriodRange) -> Double {
            var filter = TransactionFilter()
            filter.dateRange = range.start ... range.end
            filter.types = [.expense]
            return builder.summary(for: session.fetchTransactions(filter, in: scope)).expense
        }
        let current = expense(thisWeek)
        let previous = expense(lastWeek)

        let content = UNMutableNotificationContent()
        let title = L10n.text("Haftalık özet")
        content.title = session.profileLabel(id: scope.profileID).map { "\(title) · \($0)" } ?? title
        content.body = body(current: current, previous: previous, currency: converter.mainCurrency)
        content.sound = .default

        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate)
        let request = UNNotificationRequest(
            identifier: identifier,
            content: content,
            trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        )
        center.add(request)
    }

    /// "Bu hafta ₺4.200 harcadın; geçen haftadan %12 az."
    static func body(current: Double, previous: Double, currency: Currency) -> String {
        guard current > 0 else {
            return L10n.text("Bu hafta hiç harcama girmedin. Eklemeyi unuttuğun bir şey var mı?")
        }
        let spent = Formatters.money(current, currency: currency)
        guard previous > 0 else {
            return L10n.format("Bu hafta %@ harcadın.", spent)
        }
        let change = (current - previous) / previous * 100
        if abs(change) < 1 {
            return L10n.format("Bu hafta %@ harcadın; geçen haftayla aynı.", spent)
        }
        return change < 0
            ? L10n.format("Bu hafta %@ harcadın; geçen haftadan %@ az.", spent, Formatters.percent(change))
            : L10n.format("Bu hafta %@ harcadın; geçen haftadan %@ fazla.", spent, Formatters.percent(change))
    }
}
