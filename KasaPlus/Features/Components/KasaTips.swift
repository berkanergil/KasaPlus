import SwiftUI
import TipKit

// Uygulama içi ipuçları (TipKit, iOS 17+). Her ipucu bağlamında ve bir kez gösterilir;
// kullanıcı kapatınca ya da ipucunun anlattığı işi yapınca bir daha çıkmaz.
// Aynı anda en fazla bir ipucu görünür (bkz. `KasaTips.configure`).

@MainActor
enum KasaTips {

    /// Uygulama açılışında bir kez çağrılır.
    static func configure() {
        #if DEBUG
        if ScreenshotSeeder.isRequested || ScreenshotSeeder.isSignInRequested {
            Tips.hideAllTipsForTesting()
        }
        // Tüm ipuçlarını kurallardan bağımsız göstermek için (yalnızca geliştirme).
        if ProcessInfo.processInfo.arguments.contains("-KasaPlusShowAllTips") {
            Tips.showAllTipsForTesting()
        }
        #endif
        // Bir ipucu kapatıldıktan sonra sıradaki ipucu için bir saat beklenir; kullanıcı
        // ipucu yağmuruna tutulmaz.
        try? Tips.configure([.displayFrequency(.hourly)])
    }

    /// Bir kayıt (gelir/gider) eklendiğinde çağrılır.
    static func transactionAdded() {
        FirstEntryTip.hasAddedEntry = true
        Task { await SiriTip.entryAdded.donate() }
    }
}

/// Özet: hiç kayıt yokken, hızlı ekleme düğmelerinin hemen altında.
struct FirstEntryTip: Tip {
    @Parameter static var hasAddedEntry: Bool = false

    var title: Text { Text("İlk kaydını ekle") }
    var message: Text? { Text("Gelir ya da Gider'e dokun, tutarı ve kategoriyi seç — iki dokunuşta biter.") }
    var image: Image? { Image(systemName: "plus.circle.fill") }

    var rules: [Rule] {
        #Rule(Self.$hasAddedEntry) { $0 == false }
    }
}

/// Özet: kullanıcı elle 3 kayıt ekledikten sonra Siri'yi tanıtır.
struct SiriTip: Tip {
    static let entryAdded = Event(id: "entryAdded")

    var title: Text { Text("Siri ile daha da hızlı") }
    var message: Text? { Text("\"Kasaya gider ekle\" ya da \"Kasaya market gideri ekle\" de; uygulamayı açmadan kaydet.") }
    var image: Image? { Image(systemName: "mic.fill") }

    var rules: [Rule] {
        #Rule(Self.entryAdded) { $0.donations.count >= 3 }
    }
}

/// Planlı: ilk girişte.
struct PlannedPaymentsTip: Tip {
    var title: Text { Text("Faturalarını unutma") }
    var message: Text? { Text("Kira, kredi kartı, aidat… Buraya ekle; vadeden önce hatırlatalım, bildirimden \"Ödedim\" diyerek gidere çevir.") }
    var image: Image? { Image(systemName: "calendar.badge.clock") }
}

/// Raporlar: en az bir kayıt varken ilk girişte.
struct ReportsTip: Tip {
    var title: Text { Text("Dönemleri karşılaştır") }
    var message: Text? { Text("Bugün, hafta, ay ya da yıl seç; oklarla önceki dönemlere git ve geçen dönemle farkı gör.") }
    var image: Image? { Image(systemName: "chart.pie.fill") }
}

/// Özet: profil menüsü. Kullanıcı ilk kaydını ekledikten sonra gösterilir;
/// profil eklenince ya da değiştirilince bir daha çıkmaz.
struct ProfileTip: Tip {
    var title: Text { Text("İşini ve kişisel harcamanı ayır") }
    var message: Text? { Text("Buradan \"İş\" gibi yeni bir profil ekle; kayıtlar ve raporlar profile göre ayrı tutulur.") }
    var image: Image? { Image(systemName: "person.2.fill") }

    var rules: [Rule] {
        #Rule(FirstEntryTip.$hasAddedEntry) { $0 == true }
    }
}

/// Kayıt ekleme: birden çok kaydı tek seferde girme. Satır eklenince bir daha çıkmaz.
struct MultiEntryTip: Tip {
    var title: Text { Text("Hepsini tek seferde gir") }
    var message: Text? { Text("\"Satır ekle\" ile istediğin kadar kayıt ekle, tek \"Kaydet\" ile hepsini birden kaydet.") }
    var image: Image? { Image(systemName: "list.bullet.rectangle.portrait") }
}

/// Ayarlar: eşlenmiş bir Apple Watch varsa.
struct WatchTip: Tip {
    @Parameter static var isWatchPaired: Bool = false

    var title: Text { Text("Kasa+ saatinde de var") }
    var message: Text? { Text("Apple Watch'tan kayıt ekle; bakiyeni görmek için kadranına Kasa+ komplikasyonunu ekle.") }
    var image: Image? { Image(systemName: "applewatch") }

    var rules: [Rule] {
        #Rule(Self.$isWatchPaired) { $0 == true }
    }
}
