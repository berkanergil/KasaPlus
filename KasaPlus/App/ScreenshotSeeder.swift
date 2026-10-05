#if DEBUG
import Foundation
import SwiftData

/// App Store ekran görüntüleri için örnek veri. Yalnızca Debug derlemesinde vardır.
///
/// Uygulama `-KasaPlusScreenshotData` açılış parametresiyle başlatılınca örnek bir
/// kullanıcıyla oturum açılır, o kullanıcının verisi silinip gerçekçi bir ay
/// (kategoriler, işlemler, planlı ödemeler) iki profille ("Kişisel", "İş")
/// yeniden kurulur.
/// `-KasaPlusScreenshotSignIn` ise giriş ekranını geliştirici düğmesi olmadan açar.
@MainActor
enum ScreenshotSeeder {

    static let launchArgument = "-KasaPlusScreenshotData"

    static var isRequested: Bool {
        ProcessInfo.processInfo.arguments.contains(launchArgument)
    }

    /// Giriş ekranının görüntüsü için: oturum kapalı açılır, geliştirici düğmesi gizlenir.
    static let signInArgument = "-KasaPlusScreenshotSignIn"

    static var isSignInRequested: Bool {
        ProcessInfo.processInfo.arguments.contains(signInArgument)
    }

    static func seed(session: AppSession, context: ModelContext) {
        wipe(userID: session.user.id, context: context)
        try? session.categoryRepository.seedDefaultsIfNeeded()
        session.reloadLookups()

        // Profiller: otomatik "Kişisel" + "İş"
        session.refreshProfilesAfterSync()
        session.saveProfile(ProfileDraft(name: L10n.text("İş")))
        guard let personalID = session.profiles.first?.id,
              let businessID = session.profiles.last?.id, personalID != businessID else { return }
        session.selectProfile(id: personalID)

        // Kategoriler
        let expense: [(String, String, String)] = [
            ("Market", "cart.fill", "#46A758"),
            ("Kira", "house.fill", "#F76808"),
            ("Faturalar", "bolt.fill", "#FFB224"),
            ("Ulaşım", "car.fill", "#0091FF"),
            ("Restoran", "bag.fill", "#E5484D"),
            ("Sağlık", "cross.case.fill", "#8E4EC6"),
        ]
        let income: [(String, String, String)] = [
            ("Maaş", "banknote.fill", "#12A594"),
            ("Serbest İş", "star.fill", "#3E63DD"),
            ("Satış", "bag.fill", "#30A46C"),
        ]
        // İş profilinde kullanılan ek gider kategorileri (kategoriler profiller arasında ortaktır)
        let businessExpense: [(String, String, String)] = [
            ("Tedarikçi", "shippingbox.fill", "#A18072"),
            ("Personel", "person.2.fill", "#D6409F"),
        ]
        for (name, icon, color) in expense {
            session.saveCategory(CategoryDraft(id: nil, name: name, iconName: icon, colorHex: color, type: .expense))
        }
        for (name, icon, color) in businessExpense {
            session.saveCategory(CategoryDraft(id: nil, name: name, iconName: icon, colorHex: color, type: .expense))
        }
        for (name, icon, color) in income {
            session.saveCategory(CategoryDraft(id: nil, name: name, iconName: icon, colorHex: color, type: .income))
        }
        func category(_ name: String) -> UUID? {
            session.categories.first { $0.name == name }?.id
        }

        // Bu ay ve geçen ay
        let calendar = Calendar.turkish
        let today = calendar.startOfDay(for: .now)
        let monthStart = calendar.dateInterval(of: .month, for: today)?.start ?? today
        func day(_ value: Int, monthOffset: Int = 0, hour: Int = 12) -> Date {
            let month = calendar.date(byAdding: .month, value: monthOffset, to: monthStart) ?? monthStart
            let date = calendar.date(byAdding: .day, value: value - 1, to: month) ?? month
            let withHour = calendar.date(bySettingHour: hour, minute: 15, second: 0, of: date) ?? date
            // Gelecek tarihli kayıt olmasın
            return min(withHour, .now)
        }

        let thisMonth: [(String, Double, Int, TransactionType, PaymentMethod)] = [
            ("Maaş", 42_000, 1, .income, .bankTransfer),
            ("Kira", 15_000, 3, .expense, .bankTransfer),
            ("Market", 2_340, 5, .expense, .creditCard),
            ("Ulaşım", 1_200, 6, .expense, .debitCard),
            ("Faturalar", 1_450, 9, .expense, .bankTransfer),
            ("Restoran", 940, 12, .expense, .creditCard),
            ("Market", 1_180, 14, .expense, .creditCard),
            ("Serbest İş", 8_500, 18, .income, .bankTransfer),
            ("Faturalar", 620, 20, .expense, .creditCard),
            ("Sağlık", 750, 22, .expense, .cash),
            ("Restoran", 560, 25, .expense, .cash),
            ("Market", 860, 27, .expense, .debitCard),
        ]
        let lastMonth: [(String, Double, Int, TransactionType, PaymentMethod)] = [
            ("Maaş", 42_000, 1, .income, .bankTransfer),
            ("Kira", 15_000, 3, .expense, .bankTransfer),
            ("Market", 3_120, 8, .expense, .creditCard),
            ("Faturalar", 1_980, 10, .expense, .bankTransfer),
            ("Ulaşım", 1_450, 15, .expense, .debitCard),
            ("Restoran", 1_730, 21, .expense, .creditCard),
            ("Serbest İş", 5_000, 24, .income, .bankTransfer),
        ]
        // İş profili: dükkân gelir ve giderleri
        let businessThisMonth: [(String, Double, Int, TransactionType, PaymentMethod)] = [
            ("Satış", 64_000, 2, .income, .bankTransfer),
            ("Tedarikçi", 23_500, 4, .expense, .bankTransfer),
            ("Kira", 18_000, 5, .expense, .bankTransfer),
            ("Personel", 21_000, 15, .expense, .bankTransfer),
            ("Satış", 38_500, 16, .income, .creditCard),
            ("Faturalar", 2_900, 19, .expense, .bankTransfer),
        ]
        let businessLastMonth: [(String, Double, Int, TransactionType, PaymentMethod)] = [
            ("Satış", 91_000, 3, .income, .bankTransfer),
            ("Tedarikçi", 31_000, 6, .expense, .bankTransfer),
            ("Kira", 18_000, 5, .expense, .bankTransfer),
            ("Personel", 21_000, 15, .expense, .bankTransfer),
        ]
        let groups = [
            (thisMonth, 0, personalID), (lastMonth, -1, personalID),
            (businessThisMonth, 0, businessID), (businessLastMonth, -1, businessID),
        ]
        for (items, offset, profileID) in groups {
            for (name, amount, dayOfMonth, type, method) in items {
                session.saveTransaction(TransactionDraft(
                    amount: amount,
                    date: day(dayOfMonth, monthOffset: offset),
                    type: type,
                    currency: .TRY,
                    paymentMethod: method,
                    categoryID: category(name),
                    bankID: session.banks.first?.id,
                    note: "",
                    profileID: profileID
                ))
            }
        }

        // Yaklaşan planlı ödemeler
        let planned: [(String, Double, Int, String, UUID)] = [
            ("Kredi kartı ekstresi", 8_750, 2, "Faturalar", personalID),
            ("İnternet", 620, 5, "Faturalar", personalID),
            ("Kira", 15_000, 8, "Kira", personalID),
            ("Site aidatı", 1_200, 12, "Kira", personalID),
            ("Dükkân kirası", 18_000, 4, "Kira", businessID),
            ("Tedarikçi çeki", 27_500, 10, "Tedarikçi", businessID),
        ]
        for (title, amount, daysAhead, categoryName, profileID) in planned {
            let base = calendar.date(byAdding: .day, value: daysAhead, to: today) ?? today
            session.savePlannedPayment(PlannedPaymentDraft(
                title: title,
                amount: amount,
                currency: .TRY,
                dueDate: calendar.date(bySettingHour: 9, minute: 0, second: 0, of: base) ?? base,
                categoryID: category(categoryName),
                paymentMethod: .bankTransfer,
                bankID: session.banks.first?.id,
                note: "",
                reminderEnabled: true,
                profileID: profileID
            ))
        }
    }

    /// Örnek kullanıcının önceki verisini temizler.
    private static func wipe(userID: String, context: ModelContext) {
        for item in (try? context.fetch(FetchDescriptor<FinanceTransaction>(predicate: #Predicate { $0.userID == userID }))) ?? [] {
            context.delete(item)
        }
        for item in (try? context.fetch(FetchDescriptor<PlannedPayment>(predicate: #Predicate { $0.userID == userID }))) ?? [] {
            context.delete(item)
        }
        for item in (try? context.fetch(FetchDescriptor<Category>(predicate: #Predicate { $0.userID == userID }))) ?? [] {
            context.delete(item)
        }
        for item in (try? context.fetch(FetchDescriptor<Profile>(predicate: #Predicate { $0.userID == userID }))) ?? [] {
            context.delete(item)
        }
        try? context.save()
    }
}
#endif
