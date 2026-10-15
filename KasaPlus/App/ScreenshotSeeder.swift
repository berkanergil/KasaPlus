#if DEBUG
import Foundation
import SwiftData
import UIKit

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

    /// Açılışta gösterilecek ekran: `-KasaPlusScreenshotScreen islemler`
    /// (islemler, planli, raporlar, ayarlar, coklu, butce). Dokunmadan çekim için.
    static var screen: String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard isRequested, let index = arguments.firstIndex(of: "-KasaPlusScreenshotScreen"),
              index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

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
            ("Kahve", "cup.and.saucer.fill", "#A18072"),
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
        let todayOfMonth = calendar.component(.day, from: today)
        func day(_ value: Int, monthOffset: Int = 0, hour: Int? = nil) -> Date {
            // Bu ayın kayıtları ayın geçen günlerine yayılır (ayın başında çekilen
            // görüntülerde hepsi bugüne yığılmasın).
            let dayOfMonth = monthOffset == 0
                ? max(1, min(todayOfMonth, 1 + (value - 1) * max(todayOfMonth - 1, 0) / 29))
                : value
            let month = calendar.date(byAdding: .month, value: monthOffset, to: monthStart) ?? monthStart
            let date = calendar.date(byAdding: .day, value: dayOfMonth - 1, to: month) ?? month
            let withHour = calendar.date(bySettingHour: hour ?? (8 + value % 11), minute: 15, second: 0, of: date) ?? date
            // Gelecek tarihli kayıt olmasın
            return min(withHour, .now.addingTimeInterval(-60))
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
            // Sık kullanılanlarda görünsün diye aynı kahve birkaç kez
            ("Kahve", 85, 2, .expense, .cash),
            ("Kahve", 85, 4, .expense, .cash),
            ("Kahve", 85, 5, .expense, .cash),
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
                var draft = TransactionDraft(
                    amount: amount,
                    date: day(dayOfMonth, monthOffset: offset),
                    type: type,
                    currency: .TRY,
                    paymentMethod: method,
                    categoryID: category(name),
                    note: name == "Kahve" ? "Kahve" : "",
                    profileID: profileID
                )
                // Bu ayın ilk market alışverişinin fişi var
                if name == "Market", offset == 0, profileID == personalID, amount == 2_340 {
                    draft.note = "Migros"
                    draft.receiptImageData = sampleReceipt()
                }
                session.saveTransaction(draft)
            }
        }

        // Döviz hesapları (Varlıklarım'da ayrı kart olarak görünür)
        let foreign: [(String, Double, Int, Int, TransactionType, PaymentMethod, Currency)] = [
            ("Serbest İş", 1_800, 9, -1, .income, .bankTransfer, .USD),
            ("Serbest İş", 1_200, 12, 0, .income, .bankTransfer, .USD),
            ("Restoran", 64, 14, 0, .expense, .creditCard, .USD),
            ("Serbest İş", 950, 20, -1, .income, .bankTransfer, .EUR),
            ("Ulaşım", 38, 6, 0, .expense, .cash, .EUR),
        ]
        for (name, amount, dayOfMonth, offset, type, method, currency) in foreign {
            session.saveTransaction(TransactionDraft(
                amount: amount,
                date: day(dayOfMonth, monthOffset: offset),
                type: type,
                currency: currency,
                paymentMethod: method,
                categoryID: category(name),
                note: "",
                profileID: personalID
            ))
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
                note: "",
                reminderEnabled: true,
                profileID: profileID
            ))
        }

        seedBudgets(session: session, personalID: personalID, businessID: businessID, category: category)
    }

    /// Bütçeler: Kişisel'de toplam ve iki kategori, İş'te personel.
    private static func seedBudgets(session: AppSession, personalID: UUID, businessID: UUID, category: (String) -> UUID?) {
        session.selectProfile(id: businessID)
        session.saveBudget(BudgetDraft(categoryID: category("Personel"), amount: 25_000, currency: .TRY))
        session.selectProfile(id: personalID)
        // Yeşil, turuncu ve kırmızı (aşılmış) durumlar bir arada görünsün.
        session.saveBudget(BudgetDraft(categoryID: nil, amount: 35_000, currency: .TRY))
        session.saveBudget(BudgetDraft(categoryID: category("Market"), amount: 6_000, currency: .TRY))
        session.saveBudget(BudgetDraft(categoryID: category("Ulaşım"), amount: 1_500, currency: .TRY))
        session.saveBudget(BudgetDraft(categoryID: category("Restoran"), amount: 1_400, currency: .TRY))
    }

    /// Fiş görünümü için basit örnek fiş görseli.
    static func sampleReceipt() -> Data? {
        let size = CGSize(width: 600, height: 900)
        let image = UIGraphicsImageRenderer(size: size).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let lines = ["MIGROS", "", "05.10.2026  14:32", "", "SUT 1L          *42,50", "EKMEK           *15,00",
                         "PEYNIR         *289,90", "MEYVE          *186,40", "", "TOPLAM       *2.340,00"]
            for (index, line) in lines.enumerated() {
                (line as NSString).draw(
                    at: CGPoint(x: 60, y: 80 + CGFloat(index) * 60),
                    withAttributes: [.font: UIFont.monospacedSystemFont(ofSize: 30, weight: index == 0 ? .bold : .regular),
                                     .foregroundColor: UIColor.black]
                )
            }
        }
        return image.jpegData(compressionQuality: 0.6)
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
        for item in (try? context.fetch(FetchDescriptor<Budget>(predicate: #Predicate { $0.userID == userID }))) ?? [] {
            context.delete(item)
        }
        try? context.save()
    }
}
#endif
