import AppIntents
import Foundation
import SwiftData

// Siri, Kestirmeler, Spotlight ve Eylem Düğmesi için uygulama eylemleri.
//
// Eylemler uygulama açılmadan, arka planda çalışır. `AppSession` o anda
// kurulmamış olabileceği için veriye doğrudan (bildirimdeki "Ödedim" düğmesi
// gibi) paylaşılan konteyner üzerinden erişilir; yazmadan sonra açık ekranlar
// ve Apple Watch `NotificationRouter.onDataChanged` ile tazelenir.
//
// Siri ifadeleri Türkçe yazılır (geliştirme dili); diğer diller
// `AppShortcuts.strings` dosyalarında çevrilir — yeni dil eklemek kod gerektirmez.

// MARK: - Veri erişimi

@MainActor
enum IntentDataAccess {

    struct Context {
        let modelContext: ModelContext
        let userID: String
    }

    static func context() throws -> Context {
        guard let userID = KeychainStore().get(KeychainStore.Key.userID) else {
            throw KasaIntentError.signedOut
        }
        let container: ModelContainer
        if let shared = NotificationContainer.shared {
            container = shared
        } else {
            // Normalde `KasaPlusApp.init` konteyneri kurar; bu yalnızca bir güvenlik ağıdır.
            container = PersistenceController.makeContainer()
            NotificationContainer.shared = container
        }
        return Context(modelContext: container.mainContext, userID: userID)
    }

    static func profiles() -> [Profile] {
        guard let context = try? context() else { return [] }
        return (try? SwiftDataProfileRepository(context: context.modelContext, userID: context.userID).fetchAll()) ?? []
    }

    /// Eylemin yazacağı/okuyacağı profil: seçilmişse o, değilse uygulamadaki etkin profil.
    static func scope(for entity: ProfileEntity?, context: Context) -> ProfileScope? {
        // Profili olmayan eski kayıtlar varsa (ör. iCloud'dan yeni geldiyse) önce atanır.
        ProfileMigrator.migrateIfNeeded(userID: context.userID, context: context.modelContext)
        let profiles = (try? SwiftDataProfileRepository(context: context.modelContext, userID: context.userID).fetchAll()) ?? []
        if let entity, profiles.contains(where: { $0.id == entity.profileID }) {
            return ProfileScope(
                profileID: entity.profileID,
                includesUnassigned: profiles.first?.id == entity.profileID,
                knownProfileIDs: Set(profiles.map(\.id))
            )
        }
        return ActiveProfilePreference.resolve(userID: context.userID, profiles: profiles)
    }

    /// Profilin ana para birimi; profile özel değilse Ayarlar'daki varsayılan.
    static func currency(for scope: ProfileScope?) -> Currency {
        let profileCurrency = profiles().first { $0.id == scope?.profileID }?.mainCurrency
        return profileCurrency ?? AppSettings().defaultMainCurrency
    }

    /// Birden çok profil varken onay cümlesine eklenen profil adı.
    static func profileName(for scope: ProfileScope?) -> String? {
        let all = profiles()
        guard all.count > 1, let scope else { return nil }
        return all.first { $0.id == scope.profileID }?.name
    }

    static func categories(isIncome: Bool) -> [Category] {
        guard let context = try? context() else { return [] }
        let repository = SwiftDataCategoryRepository(context: context.modelContext, userID: context.userID)
        let all = (try? repository.fetchAll()) ?? []
        return all.filter { ($0.type == .income) == isIncome }
    }

    /// Açık ekranların ve Watch özetinin tazelenmesi.
    static func notifyDataChanged() {
        NotificationRouter.shared.onDataChanged?()
    }
}

enum KasaIntentError: Error, CustomLocalizedStringResourceConvertible {
    case signedOut
    case invalidAmount
    case saveFailed

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .signedOut: return "Önce Kasa+ uygulamasında giriş yapın."
        case .invalidAmount: return "Tutar sıfırdan büyük olmalı."
        case .saveFailed: return "Kayıt eklenemedi. Lütfen Kasa+ uygulamasını açıp tekrar deneyin."
        }
    }
}

// MARK: - Kategoriler

/// Gider kategorisi. Gelir ve gider ayrı tiplerdir; böylece "market gideri"
/// dendiğinde Siri yalnızca gider kategorilerini önerir.
struct ExpenseCategoryEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Gider Kategorisi"
    static var defaultQuery = ExpenseCategoryQuery()

    /// "e:<UUID>" — gelir ve gider kategorileri sistemin önbelleğinde karışmasın diye
    /// kimlikler türe göre öneklenir.
    let id: String
    let categoryID: UUID
    let name: String

    init(categoryID: UUID, name: String) {
        self.id = "e:" + categoryID.uuidString
        self.categoryID = categoryID
        self.name = name
    }

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct ExpenseCategoryQuery: EntityStringQuery {
    @MainActor
    func entities(for identifiers: [String]) async throws -> [ExpenseCategoryEntity] {
        all().filter { identifiers.contains($0.id) }
    }

    @MainActor
    func entities(matching string: String) async throws -> [ExpenseCategoryEntity] {
        all().filter { $0.name.localizedCaseInsensitiveContains(string) }
    }

    @MainActor
    func suggestedEntities() async throws -> [ExpenseCategoryEntity] { all() }

    @MainActor
    private func all() -> [ExpenseCategoryEntity] {
        IntentDataAccess.categories(isIncome: false).map { ExpenseCategoryEntity(categoryID: $0.id, name: $0.name) }
    }
}

struct IncomeCategoryEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Gelir Kategorisi"
    static var defaultQuery = IncomeCategoryQuery()

    /// "i:<UUID>" — gelir ve gider kategorileri sistemin önbelleğinde karışmasın diye
    /// kimlikler türe göre öneklenir.
    let id: String
    let categoryID: UUID
    let name: String

    init(categoryID: UUID, name: String) {
        self.id = "i:" + categoryID.uuidString
        self.categoryID = categoryID
        self.name = name
    }

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct IncomeCategoryQuery: EntityStringQuery {
    @MainActor
    func entities(for identifiers: [String]) async throws -> [IncomeCategoryEntity] {
        all().filter { identifiers.contains($0.id) }
    }

    @MainActor
    func entities(matching string: String) async throws -> [IncomeCategoryEntity] {
        all().filter { $0.name.localizedCaseInsensitiveContains(string) }
    }

    @MainActor
    func suggestedEntities() async throws -> [IncomeCategoryEntity] { all() }

    @MainActor
    private func all() -> [IncomeCategoryEntity] {
        IntentDataAccess.categories(isIncome: true).map { IncomeCategoryEntity(categoryID: $0.id, name: $0.name) }
    }
}

// MARK: - Profiller

/// Kayıtların yazılacağı profil (ör. "Kişisel", "İş"). Eylemlerde isteğe bağlıdır;
/// seçilmezse uygulamadaki etkin profil kullanılır.
struct ProfileEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Profil"
    static var defaultQuery = ProfileQuery()

    let id: String
    let profileID: UUID
    let name: String

    init(profileID: UUID, name: String) {
        self.id = profileID.uuidString
        self.profileID = profileID
        self.name = name
    }

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct ProfileQuery: EntityStringQuery {
    @MainActor
    func entities(for identifiers: [String]) async throws -> [ProfileEntity] {
        all().filter { identifiers.contains($0.id) }
    }

    @MainActor
    func entities(matching string: String) async throws -> [ProfileEntity] {
        all().filter { $0.name.localizedCaseInsensitiveContains(string) }
    }

    @MainActor
    func suggestedEntities() async throws -> [ProfileEntity] { all() }

    @MainActor
    private func all() -> [ProfileEntity] {
        IntentDataAccess.profiles().map { ProfileEntity(profileID: $0.id, name: $0.name) }
    }
}

// MARK: - Gider / gelir ekle

struct AddExpenseIntent: AppIntent {
    init() {
        // Watch bağlantısının bu açılışta kurulmaması için (bkz. `WatchSyncService.activate`).
        IntentActivity.hasStarted = true
    }

    static var title: LocalizedStringResource = "Gider Ekle"
    static var description = IntentDescription("Kasa+'ya yeni bir gider kaydı ekler.")

    @Parameter(title: "Tutar", requestValueDialog: IntentDialog("Ne kadar?"))
    var amount: Double

    @Parameter(title: "Kategori", requestValueDialog: IntentDialog("Hangi kategori?"))
    var expenseCategory: ExpenseCategoryEntity

    /// İsteğe bağlı; Siri sormaz, seçilmezse etkin profil kullanılır.
    @Parameter(title: "Profil")
    var profile: ProfileEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$expenseCategory) için \(\.$amount) gider ekle") {
            \.$profile
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text = try TransactionIntentWriter.add(type: .expense, amount: amount, categoryID: expenseCategory.categoryID, categoryName: expenseCategory.name, profile: profile)
        return .result(dialog: IntentDialog(stringLiteral: text))
    }
}

struct AddIncomeIntent: AppIntent {
    init() {
        // Watch bağlantısının bu açılışta kurulmaması için (bkz. `WatchSyncService.activate`).
        IntentActivity.hasStarted = true
    }

    static var title: LocalizedStringResource = "Gelir Ekle"
    static var description = IntentDescription("Kasa+'ya yeni bir gelir kaydı ekler.")

    @Parameter(title: "Tutar", requestValueDialog: IntentDialog("Ne kadar?"))
    var amount: Double

    @Parameter(title: "Kategori", requestValueDialog: IntentDialog("Hangi kategori?"))
    var incomeCategory: IncomeCategoryEntity

    /// İsteğe bağlı; Siri sormaz, seçilmezse etkin profil kullanılır.
    @Parameter(title: "Profil")
    var profile: ProfileEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$incomeCategory) için \(\.$amount) gelir ekle") {
            \.$profile
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text = try TransactionIntentWriter.add(type: .income, amount: amount, categoryID: incomeCategory.categoryID, categoryName: incomeCategory.name, profile: profile)
        return .result(dialog: IntentDialog(stringLiteral: text))
    }
}

@MainActor
private enum TransactionIntentWriter {
    /// Kaydı ekler ve Siri'nin söyleyeceği onay cümlesini döner.
    static func add(
        type: TransactionType,
        amount: Double,
        categoryID: UUID,
        categoryName: String,
        profile: ProfileEntity?
    ) throws -> String {
        guard amount > 0 else { throw KasaIntentError.invalidAmount }
        let context = try IntentDataAccess.context()
        let currency = AppSettings().defaultEntryCurrency
        let scope = IntentDataAccess.scope(for: profile, context: context)

        let repository = SwiftDataTransactionRepository(context: context.modelContext, userID: context.userID, scope: scope)
        let draft = TransactionDraft(
            amount: amount,
            date: .now,
            type: type,
            currency: currency,
            paymentMethod: .cash,
            categoryID: categoryID,
            note: ""
        )
        do {
            _ = try repository.save(draft)
        } catch {
            throw KasaIntentError.saveFailed
        }
        IntentDataAccess.notifyDataChanged()

        let money = Formatters.money(amount, currency: currency)
        let text = type == .expense
            ? L10n.format("%@ tutarında %@ gideri eklendi.", money, categoryName)
            : L10n.format("%@ tutarında %@ geliri eklendi.", money, categoryName)
        return IntentDataAccess.profileName(for: scope).map { "\($0) · \(text)" } ?? text
    }
}

// MARK: - İleri (planlı) ödeme ekle

struct AddPlannedPaymentIntent: AppIntent {
    init() {
        // Watch bağlantısının bu açılışta kurulmaması için (bkz. `WatchSyncService.activate`).
        IntentActivity.hasStarted = true
    }

    static var title: LocalizedStringResource = "İleri Ödeme Ekle"
    static var description = IntentDescription("Kasa+'ya ileri tarihli planlı bir ödeme ekler; vadesinde hatırlatılır.")

    @Parameter(title: "Başlık", requestValueDialog: IntentDialog("Ödemenin adı ne?"))
    var paymentTitle: String

    @Parameter(title: "Tutar", requestValueDialog: IntentDialog("Ne kadar?"))
    var amount: Double

    @Parameter(title: "Tarih", kind: .date, requestValueDialog: IntentDialog("Ne zaman ödenecek?"))
    var dueDate: Date

    @Parameter(title: "Kategori", requestValueDialog: IntentDialog("Hangi kategori?"))
    var expenseCategory: ExpenseCategoryEntity

    /// İsteğe bağlı; Siri sormaz, seçilmezse etkin profil kullanılır.
    @Parameter(title: "Profil")
    var profile: ProfileEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$dueDate) tarihinde \(\.$paymentTitle) için \(\.$amount) ödeme ekle") {
            \.$expenseCategory
            \.$profile
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard amount > 0 else { throw KasaIntentError.invalidAmount }
        let title = paymentTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw KasaIntentError.saveFailed }

        let context = try IntentDataAccess.context()
        let currency = AppSettings().defaultEntryCurrency
        let calendar = Calendar.turkish
        // Hatırlatmalar sabah gelsin diye vade saati 09:00'a çekilir.
        let due = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: dueDate) ?? dueDate

        var draft = PlannedPaymentDraft.empty(currency: currency)
        draft.title = title
        draft.amount = amount
        draft.dueDate = due
        draft.categoryID = expenseCategory.categoryID
        draft.paymentMethod = .bankTransfer
        draft.reminderEnabled = true

        let scope = IntentDataAccess.scope(for: profile, context: context)
        let repository = SwiftDataPlannedPaymentRepository(context: context.modelContext, userID: context.userID, scope: scope)
        do {
            _ = try repository.save(draft)
        } catch {
            throw KasaIntentError.saveFailed
        }
        IntentDataAccess.notifyDataChanged()

        var text = L10n.format(
            "%@ için %@ tutarında ödeme %@ tarihine eklendi.",
            title,
            Formatters.money(amount, currency: currency),
            due.formatted(.dateTime.day().month(.wide).locale(AppLanguage.current.locale))
        )
        if let profileName = IntentDataAccess.profileName(for: scope) {
            text = "\(profileName) · \(text)"
        }
        return .result(dialog: IntentDialog(stringLiteral: text))
    }
}

// MARK: - Bu ayın özeti

struct MonthlySummaryIntent: AppIntent {
    init() {
        // Watch bağlantısının bu açılışta kurulmaması için (bkz. `WatchSyncService.activate`).
        IntentActivity.hasStarted = true
    }

    static var title: LocalizedStringResource = "Bu Ayın Özeti"
    static var description = IntentDescription("Bu ayın gelirini, giderini ve net bakiyesini söyler.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = try IntentDataAccess.context()
        let scope = IntentDataAccess.scope(for: nil, context: context)
        let currency = IntentDataAccess.currency(for: scope)
        let converter = CurrencyConverter(snapshot: ExchangeRateService().snapshot, mainCurrency: currency)

        let range = PeriodRange.make(period: .month, offset: 0)
        var filter = TransactionFilter()
        filter.dateRange = range.start ... range.end
        let repository = SwiftDataTransactionRepository(context: context.modelContext, userID: context.userID, scope: scope)
        let items = (try? repository.fetch(filter)) ?? []
        let summary = ReportBuilder(converter: converter).summary(for: items)

        var text = L10n.format(
            "%@ için gelir %@, gider %@. Net bakiye %@.",
            range.title,
            Formatters.money(summary.income, currency: currency),
            Formatters.money(summary.expense, currency: currency),
            Formatters.money(summary.net, currency: currency, showsSign: true)
        )
        if let profileName = IntentDataAccess.profileName(for: scope) {
            text = "\(profileName) · \(text)"
        }
        return .result(dialog: IntentDialog(stringLiteral: text))
    }
}

// MARK: - Yaklaşan ödemeler

struct UpcomingPaymentsIntent: AppIntent {
    init() {
        // Watch bağlantısının bu açılışta kurulmaması için (bkz. `WatchSyncService.activate`).
        IntentActivity.hasStarted = true
    }

    static var title: LocalizedStringResource = "Yaklaşan Ödemeler"
    static var description = IntentDescription("Önümüzdeki 30 gün içindeki planlı ödemeleri söyler.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = try IntentDataAccess.context()
        let scope = IntentDataAccess.scope(for: nil, context: context)
        let repository = SwiftDataPlannedPaymentRepository(context: context.modelContext, userID: context.userID, scope: scope)
        let upcoming = ((try? repository.fetchPending()) ?? [])
            .filter { $0.daysRemaining() <= 30 }
            .sorted { $0.dueDate < $1.dueDate }

        guard !upcoming.isEmpty else {
            return .result(dialog: IntentDialog(stringLiteral: L10n.text("Önümüzdeki 30 günde planlı ödemeniz yok.")))
        }

        let lines = upcoming.prefix(3).map { payment in
            L10n.format(
                "%@, %@, %@",
                payment.title,
                Formatters.money(payment.amount, currency: payment.currency),
                payment.dueDescription()
            )
        }
        var text = L10n.format("%lld yaklaşan ödeme var.", upcoming.count) + " " + lines.joined(separator: "; ") + "."
        if upcoming.count > 3 {
            text += " " + L10n.format("Ve %lld ödeme daha.", upcoming.count - 3)
        }
        return .result(dialog: IntentDialog(stringLiteral: text))
    }
}

// MARK: - Harcama soruları

/// Siri sorularındaki dönem: "bu hafta", "bu ay"...
enum SpendingPeriod: String, AppEnum {
    case today
    case week
    case month
    case year

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Dönem"
    static var caseDisplayRepresentations: [SpendingPeriod: DisplayRepresentation] = [
        .today: "bugün",
        .week: "bu hafta",
        .month: "bu ay",
        .year: "bu yıl",
    ]

    var reportPeriod: ReportPeriod {
        switch self {
        case .today: return .today
        case .week: return .week
        case .month: return .month
        case .year: return .year
        }
    }

    /// Cümle başında kullanılan biçim: "Bu hafta".
    var sentenceTitle: String {
        switch self {
        case .today: return L10n.text("Bugün")
        case .week: return L10n.text("Bu hafta")
        case .month: return L10n.text("Bu ay")
        case .year: return L10n.text("Bu yıl")
        }
    }
}

@MainActor
private enum SpendingQuery {
    /// Etkin profilin dönemdeki giderleri, profilin para birimine çevrilmiş.
    static func expenses(period: SpendingPeriod) throws -> (items: [FinanceTransaction], converter: CurrencyConverter, scope: ProfileScope?) {
        let context = try IntentDataAccess.context()
        let scope = IntentDataAccess.scope(for: nil, context: context)
        let converter = CurrencyConverter(
            snapshot: ExchangeRateService().snapshot,
            mainCurrency: IntentDataAccess.currency(for: scope)
        )
        let range = PeriodRange.make(period: period.reportPeriod, offset: 0)
        var filter = TransactionFilter()
        filter.dateRange = range.start ... range.end
        filter.types = [.expense]
        let repository = SwiftDataTransactionRepository(context: context.modelContext, userID: context.userID, scope: scope)
        return ((try? repository.fetch(filter)) ?? [], converter, scope)
    }

    static func withProfile(_ text: String, scope: ProfileScope?) -> String {
        IntentDataAccess.profileName(for: scope).map { "\($0) · \(text)" } ?? text
    }
}

/// "Bu ay markete ne kadar harcadım?"
struct CategorySpendingIntent: AppIntent {
    init() {
        // Watch bağlantısının bu açılışta kurulmaması için (bkz. `WatchSyncService.activate`).
        IntentActivity.hasStarted = true
    }

    static var title: LocalizedStringResource = "Kategori Harcaması"
    static var description = IntentDescription("Bir kategoride seçilen dönemde ne kadar harcadığını söyler.")

    @Parameter(title: "Kategori", requestValueDialog: IntentDialog("Hangi kategori?"))
    var expenseCategory: ExpenseCategoryEntity

    @Parameter(title: "Dönem", default: .month)
    var period: SpendingPeriod

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$period) \(\.$expenseCategory) harcaması")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let (items, converter, scope) = try SpendingQuery.expenses(period: period)
        let total = items
            .filter { $0.categoryID == expenseCategory.categoryID }
            .reduce(0) { $0 + converter.convertForReporting($1.amount, from: $1.currency).value }
        let text = total > 0
            ? L10n.format("%@ %@ için %@ harcadın.", period.sentenceTitle, expenseCategory.name, Formatters.money(total, currency: converter.mainCurrency))
            : L10n.format("%@ %@ için harcaman yok.", period.sentenceTitle, expenseCategory.name)
        return .result(dialog: IntentDialog(stringLiteral: SpendingQuery.withProfile(text, scope: scope)))
    }
}

/// "Bu hafta en çok neye harcadım?"
struct TopSpendingIntent: AppIntent {
    init() {
        // Watch bağlantısının bu açılışta kurulmaması için (bkz. `WatchSyncService.activate`).
        IntentActivity.hasStarted = true
    }

    static var title: LocalizedStringResource = "En Çok Harcama"
    static var description = IntentDescription("Seçilen dönemde en çok harcama yaptığın kategorileri söyler.")

    @Parameter(title: "Dönem", default: .month)
    var period: SpendingPeriod

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$period) en çok harcama")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let (items, converter, scope) = try SpendingQuery.expenses(period: period)
        let context = try IntentDataAccess.context()
        let categories = (try? SwiftDataCategoryRepository(context: context.modelContext, userID: context.userID).fetchAll()) ?? []
        let breakdown = ReportBuilder(converter: converter).breakdown(
            for: items,
            type: .expense,
            categoryLookup: { id in categories.first { $0.id == id } }
        )
        guard let top = breakdown.first else {
            let text = L10n.format("%@ harcama kaydın yok.", period.sentenceTitle)
            return .result(dialog: IntentDialog(stringLiteral: SpendingQuery.withProfile(text, scope: scope)))
        }
        var text = L10n.format(
            "%@ en çok %@ için harcadın: %@ (toplamın %@'i).",
            period.sentenceTitle,
            top.name,
            Formatters.money(top.total, currency: converter.mainCurrency),
            Formatters.percent(top.share * 100)
        )
        let others = breakdown.dropFirst().prefix(2).map(\.name)
        if !others.isEmpty {
            text += " " + L10n.format("Ardından %@ geliyor.", others.joined(separator: ", "))
        }
        return .result(dialog: IntentDialog(stringLiteral: SpendingQuery.withProfile(text, scope: scope)))
    }
}

// MARK: - Siri ifadeleri

struct KasaPlusShortcuts: AppShortcutsProvider {
    // "Kasa+" adındaki "+" sesli okunamaz. Info.plist'teki `INAlternativeAppNames`
    // (en fazla 3: "Kasaya", "Kasa Artıya", "Kasa Plusa") `applicationName` yerine
    // geçer. Türkçe ek isme göre değiştiği için isimler ekli yazılır, ifadelerde ek
    // yoktur: "Kasaya gider ekle" = "Kasaya" + "gider ekle".
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AddExpenseIntent(),
            phrases: [
                "\(.applicationName) gider ekle",
                "\(.applicationName) \(\.$expenseCategory) gideri ekle",
                "\(.applicationName) harcama ekle",
            ],
            shortTitle: "Gider Ekle",
            systemImageName: "minus.circle.fill"
        )
        AppShortcut(
            intent: AddIncomeIntent(),
            phrases: [
                "\(.applicationName) gelir ekle",
                "\(.applicationName) \(\.$incomeCategory) geliri ekle",
            ],
            shortTitle: "Gelir Ekle",
            systemImageName: "plus.circle.fill"
        )
        AppShortcut(
            intent: AddPlannedPaymentIntent(),
            phrases: [
                "\(.applicationName) ileri ödeme ekle",
                "\(.applicationName) planlı ödeme ekle",
                "\(.applicationName) ileri tarihli ödeme ekle",
            ],
            shortTitle: "İleri Ödeme Ekle",
            systemImageName: "calendar.badge.plus"
        )
        AppShortcut(
            intent: MonthlySummaryIntent(),
            phrases: [
                "\(.applicationName) bu ay ne kadar harcadım",
                "\(.applicationName) bu ayın özeti",
                "\(.applicationName) bakiyem ne",
                "\(.applicationName) bakiyemi sor",
                "\(.applicationName) bu ayın özetini sor",
            ],
            shortTitle: "Bu Ayın Özeti",
            systemImageName: "chart.bar.fill"
        )
        AppShortcut(
            intent: UpcomingPaymentsIntent(),
            phrases: [
                "\(.applicationName) yaklaşan ödemeler",
                "\(.applicationName) yaklaşan ödemelerim",
                "\(.applicationName) yaklaşan ödemelerimi sor",
            ],
            shortTitle: "Yaklaşan Ödemeler",
            systemImageName: "calendar.badge.clock"
        )
        AppShortcut(
            intent: CategorySpendingIntent(),
            phrases: [
                "\(.applicationName) \(\.$expenseCategory) için ne kadar harcadım",
                "\(.applicationName) \(\.$expenseCategory) harcamam",
            ],
            shortTitle: "Kategori Harcaması",
            systemImageName: "cart.fill"
        )
        AppShortcut(
            intent: TopSpendingIntent(),
            phrases: [
                "\(.applicationName) en çok neye harcadım",
                "\(.applicationName) \(\.$period) en çok neye harcadım",
            ],
            shortTitle: "En Çok Harcama",
            systemImageName: "chart.pie.fill"
        )
        // Eylem Düğmesi ve Kestirmeler: uygulamayı yeni kayıt ekranıyla açar.
        AppShortcut(
            intent: OpenQuickAddIntent(),
            phrases: [
                "\(.applicationName) hızlı kayıt",
                "\(.applicationName) yeni \(\.$kind)",
            ],
            shortTitle: "Hızlı Kayıt",
            systemImageName: "plus.circle.fill"
        )
    }
}
