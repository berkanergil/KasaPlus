import Foundation
import SwiftData

/// Tekrarlayan kayıtların periyodu. Her tekrar ayrı bir işlem/planlı ödeme
/// olarak saklanır; bu sayede raporlar ve hatırlatmalar doğrudan çalışmaya devam eder.
enum RecurrenceFrequency: String, CaseIterable, Codable, Identifiable, Hashable, Sendable {
    case weekly
    case monthly

    var id: String { rawValue }

    var title: String {
        switch self {
        case .weekly: return L10n.text("Her hafta")
        case .monthly: return L10n.text("Her ay")
        }
    }

    var shortTitle: String {
        switch self {
        case .weekly: return L10n.text("Haftalık")
        case .monthly: return L10n.text("Aylık")
        }
    }

    private var calendarComponent: Calendar.Component {
        switch self {
        case .weekly: return .weekOfYear
        case .monthly: return .month
        }
    }

    /// Başlangıç ve bitiş günleri dahil olacak şekilde tekrar tarihlerini üretir.
    func occurrenceDates(
        from startDate: Date,
        through endDate: Date,
        calendar: Calendar = .turkish
    ) -> [Date] {
        let lastMoment = endDate.endOfDay(calendar)
        guard startDate <= lastMoment else { return [] }

        var dates: [Date] = []
        var date = startDate
        while date <= lastMoment {
            dates.append(date)
            guard let next = calendar.date(byAdding: calendarComponent, value: 1, to: date), next > date else {
                break
            }
            date = next
        }
        return dates
    }
}

/// Vadeden ne kadar önce hatırlatılacağı. Kullanıcı birden çok seçebilir.
enum ReminderOffset: Int, CaseIterable, Codable, Identifiable, Hashable, Sendable {
    case atDue = 0
    case halfHour = 30
    case oneHour = 60
    case threeHours = 180
    case oneDay = 1440
    case threeDays = 4320
    case oneWeek = 10080

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .atDue: return L10n.text("Vade anında")
        case .halfHour: return L10n.text("30 dakika önce")
        case .oneHour: return L10n.text("1 saat önce")
        case .threeHours: return L10n.text("3 saat önce")
        case .oneDay: return L10n.text("1 gün önce")
        case .threeDays: return L10n.text("3 gün önce")
        case .oneWeek: return L10n.text("1 hafta önce")
        }
    }

    /// Yeni planlı ödemelerin varsayılanı: yalnızca vade anında.
    static let defaultSelection: Set<ReminderOffset> = [.atDue]
    /// Bu seçenek eklenmeden önceki kayıtların davranışı (1 hafta, 1 gün önce ve vade günü).
    static let legacySelection: Set<ReminderOffset> = [.oneWeek, .oneDay, .atDue]
}

/// Vade geçtikten sonra, ödendi işaretlenene kadar yeniden hatırlatma sıklığı.
enum ReminderRepeat: String, CaseIterable, Codable, Identifiable, Hashable, Sendable {
    case none
    case halfHourly
    case hourly
    case daily

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return L10n.text("Yinelenmesin")
        case .halfHourly: return L10n.text("Her yarım saat")
        case .hourly: return L10n.text("Her saat")
        case .daily: return L10n.text("Her gün")
        }
    }

    /// Vadeden sonraki aralık (dakika) ve sistem sınırı nedeniyle kurulan en fazla tekrar.
    var interval: (minutes: Int, count: Int)? {
        switch self {
        case .none: return nil
        case .halfHourly: return (30, 8)
        case .hourly: return (60, 12)
        case .daily: return (1440, 7)
        }
    }
}

/// Planlanan bir ödemenin durumu.
enum PlannedPaymentStatus: String, CaseIterable, Codable, Identifiable, Sendable {
    case pending
    case paid
    case cancelled

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pending: return L10n.text("Bekliyor")
        case .paid: return L10n.text("Ödendi")
        case .cancelled: return L10n.text("İptal")
        }
    }
}

/// İleri tarihli, henüz gerçekleşmemiş bir ödeme (kira, fatura, çek, tedarikçi vb.).
///
/// Vade yaklaşınca kullanıcıya bildirim gönderilir (1 hafta önce, 1 gün önce ve
/// vade günü). Vade günü gelen bildirimde "Ödedim" seçilirse kayıt otomatik olarak
/// bir **gider** işlemine dönüşür; "Ertele" seçilirse yeni vade tarihi sorulur.
@Model
final class PlannedPayment {
    var id: UUID = UUID()

    /// Kullanıcının gördüğü başlık — örn. "Dükkân kirası", "Selçuk Ecza çeki"
    var title: String = ""
    var amount: Double = 0.0
    /// `Currency.rawValue`
    var currencyRaw: String = ""
    /// Ödemenin yapılması gereken tarih ve saat (bildirimler bu saate göre kurulur)
    var dueDate: Date = Date.now

    var categoryID: UUID = UUID()
    /// `PaymentMethod.rawValue`
    var paymentMethodRaw: String = ""
    /// Nakit dışı yöntemlerde bağlı banka
    var bankID: UUID?
    var note: String?

    /// Fatura / belge fotoğrafı (JPEG). Büyük olduğu için ayrı dosyada tutulur;
    /// CloudKit'te varlık (asset) olarak eşitlenir. Tekrarlayan planlarda yalnızca
    /// eklendiği kayıtta durur (her tekrara kopyalanmaz; iCloud alanı dolmasın).
    @Attribute(.externalStorage) var receiptImageData: Data?
    /// Listelerde fotoğrafı yüklemeden simge gösterebilmek için.
    var hasReceipt: Bool = false

    /// Kaydın ait olduğu profil (`Profile.id`). Profil desteğinden önceki kayıtlarda
    /// `nil` gelir; `ProfileMigrator` bunları ilk profile atar.
    var profileID: UUID?

    /// `PlannedPaymentStatus.rawValue`
    var statusRaw: String = ""
    /// Ödendi olarak işaretlendiğinde oluşturulan gider işleminin kimliği
    var paidTransactionID: UUID?
    var paidAt: Date?

    /// Bildirim gönderilsin mi?
    var reminderEnabled: Bool = true
    /// Seçilen hatırlatma zamanları (vadeden dakika olarak, virgülle). `nil`: eski
    /// kayıt — eski varsayılan (1 hafta, 1 gün önce, vade günü) geçerli.
    var reminderOffsetsRaw: String?
    /// `ReminderRepeat.rawValue`; `nil` yinelenmez.
    var reminderRepeatRaw: String?
    /// Kaç kez ertelendi (listede bilgi amaçlı gösterilir)
    var postponeCount: Int = 0

    /// Aynı tekrar planından üretilen kayıtları birbirine bağlar.
    var recurrenceGroupID: UUID?
    /// `RecurrenceFrequency.rawValue`
    var recurrenceFrequencyRaw: String?
    /// Tekrarlama planının son günü.
    var recurrenceEndDate: Date?

    // MARK: - Çoklu kullanıcı / senkronizasyon alanları

    var userID: String = ""
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now
    var isRemoved: Bool = false
    var syncedAt: Date?

    init(
        id: UUID = UUID(),
        title: String,
        amount: Double,
        currency: Currency = .TRY,
        dueDate: Date,
        categoryID: UUID,
        paymentMethod: PaymentMethod = .bankTransfer,
        bankID: UUID? = nil,
        note: String? = nil,
        profileID: UUID? = nil,
        status: PlannedPaymentStatus = .pending,
        paidTransactionID: UUID? = nil,
        paidAt: Date? = nil,
        reminderEnabled: Bool = true,
        postponeCount: Int = 0,
        recurrenceGroupID: UUID? = nil,
        recurrenceFrequency: RecurrenceFrequency? = nil,
        recurrenceEndDate: Date? = nil,
        userID: String,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        isRemoved: Bool = false,
        syncedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.amount = amount
        self.currencyRaw = currency.rawValue
        self.dueDate = dueDate
        self.categoryID = categoryID
        self.paymentMethodRaw = paymentMethod.rawValue
        self.bankID = bankID
        self.note = note
        self.profileID = profileID
        self.statusRaw = status.rawValue
        self.paidTransactionID = paidTransactionID
        self.paidAt = paidAt
        self.reminderEnabled = reminderEnabled
        self.postponeCount = postponeCount
        self.recurrenceGroupID = recurrenceGroupID
        self.recurrenceFrequencyRaw = recurrenceFrequency?.rawValue
        self.recurrenceEndDate = recurrenceEndDate
        self.userID = userID
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.isRemoved = isRemoved
        self.syncedAt = syncedAt
    }
}

// MARK: - Tip güvenli erişimciler

extension PlannedPayment {
    var currency: Currency {
        get { Currency.from(rawValue: currencyRaw) }
        set { currencyRaw = newValue.rawValue }
    }

    var paymentMethod: PaymentMethod {
        get { PaymentMethod.from(rawValue: paymentMethodRaw) }
        set { paymentMethodRaw = newValue.rawValue }
    }

    var status: PlannedPaymentStatus {
        get { PlannedPaymentStatus(rawValue: statusRaw) ?? .pending }
        set { statusRaw = newValue.rawValue }
    }

    var recurrenceFrequency: RecurrenceFrequency? {
        get { recurrenceFrequencyRaw.flatMap(RecurrenceFrequency.init(rawValue:)) }
        set { recurrenceFrequencyRaw = newValue?.rawValue }
    }

    var isRecurring: Bool {
        recurrenceGroupID != nil && recurrenceFrequency != nil
    }

    var reminderOffsets: Set<ReminderOffset> {
        get {
            guard let reminderOffsetsRaw else { return ReminderOffset.legacySelection }
            return Set(reminderOffsetsRaw.split(separator: ",").compactMap { Int($0).flatMap(ReminderOffset.init(rawValue:)) })
        }
        set {
            reminderOffsetsRaw = newValue.map { String($0.rawValue) }.sorted().joined(separator: ",")
        }
    }

    var reminderRepeat: ReminderRepeat {
        get { reminderRepeatRaw.flatMap(ReminderRepeat.init(rawValue:)) ?? .none }
        set { reminderRepeatRaw = newValue == .none ? nil : newValue.rawValue }
    }

    /// Vadeye kalan gün sayısı (negatifse gecikmiş).
    func daysRemaining(from reference: Date = .now, calendar: Calendar = .turkish) -> Int {
        let start = calendar.startOfDay(for: reference)
        let end = calendar.startOfDay(for: dueDate)
        return calendar.dateComponents([.day], from: start, to: end).day ?? 0
    }

    func isOverdue(reference: Date = .now) -> Bool {
        status == .pending && daysRemaining(from: reference) < 0
    }

    /// "3 gün kaldı" / "Bugün" / "2 gün gecikti" gibi kısa durum metni.
    func dueDescription(from reference: Date = .now) -> String {
        guard status == .pending else {
            if let paidAt { return L10n.format("Ödendi · %@", Formatters.shortDay.string(from: paidAt)) }
            return status.title
        }
        let days = daysRemaining(from: reference)
        switch days {
        case 0: return L10n.text("Bugün ödenecek")
        case 1: return L10n.text("Yarın ödenecek")
        case let d where d > 1: return L10n.format("%lld gün kaldı", d)
        case -1: return L10n.text("1 gün gecikti")
        default: return L10n.format("%lld gün gecikti", abs(days))
        }
    }
}
