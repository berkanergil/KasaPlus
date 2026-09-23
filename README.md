# Kasa+

**Günlük gelir/gider takibi — iOS (SwiftUI, offline-first).**

Kasa+, gün içindeki harcamalarınızı ve gelirlerinizi saniyeler içinde
kaydetmek, kategorilere ayırmak ve zaman içindeki finansal durumu grafiklerle
takip etmek için tasarlandı. Uygulama **internetsiz tam fonksiyoneldir**;
bağlantı geldiğinde veriler arka planda iCloud'a yedeklenir.

---

## 1. Hızlı başlangıç (2 dakika)

1. `KasaPlus.xcodeproj` dosyasına çift tıklayın (Xcode 16 veya üzeri).
2. Üst çubukta hedef olarak **KasaPlus** + bir **iPhone simülatörü** seçin.
3. **⌘R** ile çalıştırın.

Giriş ekranında, Apple Developer hesabı henüz bağlı değilken denemek için
**"Geliştirme modunda devam et"** bağlantısını kullanabilirsiniz
(bu buton yalnızca Debug derlemelerinde görünür, App Store sürümünde yer almaz).

> Uygulama bu haliyle tamamen yerel çalışır: tüm veriler cihazda SwiftData
> ile saklanır. Bir Apple Developer hesabı tanımlayıp iCloud/CloudKit
> etkinleştirildiğinde (Adım 2) veriler otomatik olarak buluta yedeklenir.

---

## 2. Adım 1 — Sign in with Apple (gerçek giriş için)

Sign in with Apple, ücretli bir **Apple Developer Program** üyeliği gerektirir.

1. Xcode → sol panelde **KasaPlus** projesi → **TARGETS ▸ KasaPlus**
2. **Signing & Capabilities** sekmesi
3. **Team**: kendi geliştirici ekibinizi seçin
4. **Bundle Identifier**: `com.kasaplus.app` yerine size ait benzersiz bir kimlik
   yazın (örn. `com.adsoyad.kasaplus`)
5. **+ Capability** → **Sign in with Apple** ekleyin

Xcode gerekli entitlement dosyasını kendisi oluşturur. Depoda hazır bir örnek de
var: `KasaPlus.entitlements` (varsayılan olarak projeye bağlı değildir, böylece
hesap tanımlamadan da derleme yapılabilir).

### Neye ihtiyacım var?
| Bilgi | Nereden | Ne zaman |
|---|---|---|
| Apple Developer hesabı | developer.apple.com | Adım 1 |
| Benzersiz Bundle ID | Kendiniz belirlersiniz | Adım 1 |

---

## 3. Adım 2 — iCloud / CloudKit (otomatik bulut yedekleme)

SwiftData konteyneri (`Core/Persistence/PersistenceController.swift`) zaten
`cloudKitDatabase: .automatic` ile kurulu; yani CloudKit desteği kodda
hazırdır ve ek bir satır kod yazmanız gerekmez. Yapmanız gereken yalnızca
Xcode ve Developer Portal tarafındaki etkinleştirme adımlarıdır:

1. Xcode → **TARGETS ▸ KasaPlus** → **Signing & Capabilities** → **+ Capability**
   → **iCloud** ekleyin → yalnızca **CloudKit** kutucuğunu işaretleyin.
   Xcode, bundle ID'nize göre bir container oluşturup Developer Portal'a
   kaydeder (örn. `iCloud.com.adsoyad.kasaplus`).
2. `KasaPlus.entitlements` dosyasının bu container'a ve (etkinleştirdiyseniz)
   Sign in with Apple'a ait anahtarları içerdiğini doğrulayın.
3. Uygulamayı, bir iCloud hesabına giriş yapılmış **gerçek bir cihazda**
   çalıştırın (simülatörde de mümkündür, Ayarlar ▸ Apple ID ile giriş
   yapılarak — ama gerçek cihaz senkron gecikmeleri açısından daha güvenilirdir).
4. [icloud.developer.apple.com/dashboard](https://icloud.developer.apple.com/dashboard)
   üzerinden container'ınızı seçip **Development** ortamında
   `CD_FinanceTransaction`, `CD_Category`, `CD_Bank`, `CD_PlannedPayment`
   record type'larının otomatik oluştuğunu doğrulayın.
5. App Store'a göndermeden önce aynı ekrandan
   **Deploy Schema Changes to Production** yapmayı unutmayın.

Bundan sonra senkronizasyon tamamen otomatiktir — bkz. Bölüm 7.

---

## 4. Mimari

```
KasaPlus/
├── App/                      Uygulama girişi ve oturum kabı
│   ├── KasaPlusApp.swift     @main — uygulama ve oturum kurulumu
│   ├── RootView.swift        Oturum + uygulama kilidi yönlendirmesi
│   ├── MainTabView.swift     Sekmeler
│   └── AppSession.swift      Composition root (repository'ler)
├── Core/
│   ├── Models/               SwiftData modelleri ve enum'lar
│   ├── Persistence/          ModelContainer (CloudKit'e bağlı), hazır kategoriler, veri taşıma
│   ├── Repositories/         Repository protokolleri + SwiftData uygulamaları
│   ├── Auth/                 Sign in with Apple, Keychain, Face ID kilidi
│   ├── Currency/             Kur servisi (frankfurter.app) + dönüştürücü
│   ├── Notifications/        Yerel bildirimler, aksiyonlar, yönlendirme
│   ├── Reporting/            Saf hesaplama katmanı (özet, dağılım, trend)
│   └── Utils/                Tema, biçimlendiriciler, tarih yardımcıları, ayarlar
├── Features/
│   ├── Auth/                 Giriş ve kilit ekranları
│   ├── Transactions/         Liste, editör, filtre (MVVM)
│   ├── PlannedPayments/      Planlı ödemeler, editör, erteleme yaprağı
│   ├── Dashboard/            Özet ekranı
│   ├── Reports/              Donut + trend + dönem karşılaştırma
│   ├── Categories/           Kategori yönetimi ve editörü
│   ├── Banks/                Banka yönetimi
│   ├── Settings/             Ayarlar
│   └── Components/           Paylaşılan görünümler
└── Resources/                Assets.xcassets (ikon, renkler)
```

**Katmanlar (MVVM + Repository):**

```
View  →  ViewModel  →  Repository protokolü  →  SwiftData (yerel, CloudKit ile otomatik senkronize)
```

- ViewModel'ler SwiftData'yı doğrudan bilmez; yalnızca protokolleri kullanır.
- `AppSession` her yazma işleminden sonra `dataVersion` sayacını artırır;
  ekranlar bu değişimi izleyerek kendini tazeler.
- Rapor hesaplamaları (`Core/Reporting/ReportBuilder.swift`) tamamen saf
  fonksiyonlardır — UI'dan bağımsız olarak test edilebilir.

### Genişletilebilirlik (PRD Bölüm 7)
| Gereksinim | Nasıl karşılandı |
|---|---|
| Çoklu kullanıcıya geçiş | Tüm modellerde `userID` alanı baştan var; repository'ler kullanıcıya göre filtreler. Kimlik değişiminde `OwnershipMigrator` verileri taşır. |
| Yeni kategori / ödeme yöntemi | `PaymentMethod` ve `Currency` enum'larına case eklemek yeterli; veritabanında `rawValue` saklandığı için göç gerekmez. |
| Veri kaynağı değişimi | `TransactionRepositoryProtocol` / `CategoryRepositoryProtocol` / `BankRepositoryProtocol` / `PlannedPaymentRepositoryProtocol` soyutlamaları — ViewModel'ler SwiftData'ya doğrudan bağlı değildir. |

---

## 5. Planlı Ödemeler ve hatırlatmalar

Gelir/gider gibi ayrı bir sekmedir (**Planlı**). Kira, fatura, çek, tedarikçi
ödemesi gibi ileri tarihli ödemeleri buraya kaydedersiniz.

**Bildirimler (tamamı yerel — sunucu veya push sertifikası gerekmez):**

| Ne zaman | İçerik |
|---|---|
| Vadeden **1 hafta** önce | "Yaklaşan ödeme: … — vade …" |
| Vadeden **1 gün** önce | "Yarın ödeme günü: …" |
| **Vade günü** | "Bugün ödeme günü: … — bu tutar giderlere eklensin mi?" + **Ödedim** / **Ertele** butonları |

- **Ödedim** → planlanan ödeme otomatik olarak bir **gider işlemine** dönüşür
  (tutar, para birimi, kategori, ödeme yöntemi ve banka bilgisi taşınır).
  Uygulama kapalıyken de çalışır: iOS uygulamayı arka planda başlatır,
  kayıt yazılır ve bildirimler iptal edilir.
- **Ertele** → uygulama öne gelir ve tarih seçme yaprağı açılır
  (hızlı seçenekler: 1 gün / 3 gün / 1 hafta / 15 gün / 1 ay, ya da takvimden).
  Yeni vadeye göre üç hatırlatma baştan kurulur.

Aynı işlemler listede kaydırma hareketiyle de yapılabilir (sola: Sil / Ertele,
sağa: Ödedim). Ödenen bir kaydı "Geri al" ile geri çevirdiğinizde oluşturulan
gider işlemi de silinir.

Bildirim izni ilk planlı ödeme kaydedilirken istenir; Ayarlar ▸ Bildirimler
bölümünden durum görüntülenebilir. iOS uygulama başına en fazla 64 bekleyen
bildirim tuttuğu için vadesi en yakın **20** ödeme planlanır; kırpma olursa
Ayarlar'da uyarı gösterilir.

---

## 6. Ödeme yöntemleri ve bankalar

Ödeme yöntemleri: **Nakit, Kredi Kartı, Banka Kartı, Banka Transferi, Çek.**

Nakit **dışındaki** her yöntemde kayıt ekranında bir **Banka** alanı belirir.
Uygulama dört hazır bankayla gelir — Ziraat Bankası, İş Bankası, Akbank, TEB —
ve **Ayarlar ▸ Yönetim ▸ Bankalar** ekranından:

- yeni banka eklenebilir,
- adı değiştirilebilir,
- **Düzenle** moduna girip sürükleyerek sıralanabilir,
- silinebilir (bağlı işlemler korunur, "Silinmiş banka" olarak görünür).

Aynı düzenle/sırala/sil yetenekleri **Kategoriler** ekranında da vardır.
Bu sıra, kayıt ekranındaki kategori ve banka listelerinde de geçerlidir.

İşlem listesinde banka adı satır altında görünür ve filtre ekranından
bankaya göre filtreleme yapılabilir.

---

## 7. Senkronizasyon nasıl çalışıyor?

Kasa+ kendi senkron mantığını yazmaz — SwiftData'nın **CloudKit** entegrasyonu
üzerine kurulur:

1. Her kayıt önce yerel SwiftData deposuna yazılır; arayüz anında güncellenir
   (offline-first).
2. Adım 2'deki iCloud/CloudKit yeteneği etkinleştirildiğinde, SwiftData
   değişiklikleri arka planda otomatik olarak kullanıcının **private
   CloudKit veritabanına** gönderir ve oradan çeker.
3. Aynı Apple hesabıyla (aynı iCloud hesabı) oturum açılmış başka bir cihaza
   uygulama kurulduğunda veriler otomatik olarak iner — elle bir "yedekle"
   veya "geri yükle" işlemi gerekmez.
4. Çakışma çözümü ve zamanlama tamamen Apple'ın CloudKit/SwiftData
   altyapısı tarafından yönetilir; uygulama tarafında ayrı bir kuyruk,
   mezar taşı (tombstone) veya arka plan görevi yoktur.

Ayarlar ▸ **Bulut Yedekleme** bölümü yalnızca bilgilendirme amaçlıdır;
etkileşimli bir buton içermez.

---

## 8. Çoklu para birimi

- Her işlem kendi para birimini taşır (TRY / USD / EUR / GBP).
- İşlem listesinde kayıtlar **orijinal** para birimiyle gösterilir; altında
  ana para birimi karşılığı (`≈ ₺…`) ikincil satır olarak görünür.
- Raporlarda tüm tutarlar **ana para birimine** (varsayılan TRY) çevrilerek toplanır.
- Kur kaynağı: [frankfurter.app](https://www.frankfurter.app) — ücretsiz, API
  anahtarı gerektirmez, ECB verisi. **Günde bir kez** çekilir ve
  `Application Support/exchange-rates.json` içinde cache'lenir.
- Kur alınamazsa son bilinen kur kullanılır ve ekranda uyarı gösterilir.

Ana para birimini **Ayarlar ▸ Para Birimi** bölümünden değiştirebilirsiniz.

---

## 9. Güvenlik

- Oturum bilgileri (userID, Apple kimliği, ad, e-posta) **Keychain**'de saklanır
  (`kSecAttrAccessibleAfterFirstUnlock`), UserDefaults'ta değil.
- Uygulama kilidi: **Face ID / Touch ID**, başarısızlıkta **cihaz parolası**
  fallback'i (`LAPolicy.deviceOwnerAuthentication`). Arka planda 15 saniyeden
  uzun kalınırsa yeniden kilitlenir.
- Bulut yedeği, kullanıcının kendi iCloud hesabına ait **private CloudKit
  veritabanında** tutulur; yalnızca aynı Apple hesabıyla oturum açılmış
  cihazlar erişebilir, üçüncü bir sunucu veya servis devrede değildir.

### Hesap silme (App Store Review Guideline 5.1.1(v))

Hesap oluşturmayı destekleyen uygulamalar, hesabın uygulama içinden kalıcı
olarak silinebilmesine de izin vermek zorundadır. Kasa+'ta bu akış
**Ayarlar ▸ Profil ▸ Hesabı sil** altındadır:

1. Silinecek kayıtların sayısı (işlem, planlı ödeme, kategori, banka) gösterilir.
2. Kullanıcı onayladıktan sonra `AccountDeletionService.deleteUserData(...)`
   kullanıcıya ait tüm SwiftData kayıtlarını tek tek siler (toplu silme yerine —
   CloudKit aynalaması yalnızca nesne bazlı silmeleri buluta taşır), bildirim
   hatırlatmalarını iptal eder, uygulama kilidini kapatır ve tercihleri
   varsayılana döndürür.
3. "Hesabınız silindi" onayı gösterilir; kullanıcı kapattığında
   `finalizeSignOut(...)` Keychain'deki oturumu siler ve uygulama giriş ekranına
   döner.

Uygulamanın sunucusu olmadığı için Apple'ın oturum belirtecini geçersiz kılan
sunucu tarafı `revoke` uç noktası kullanılmaz; silme ekranında kullanıcıya, iOS
Ayarlar ▸ Apple Kimliği ▸ Şifre ve Güvenlik ▸ "Apple ile Oturum Aç" listesinden
uygulamanın erişimini kaldırabileceği bir kısayol sunulur.

---

## 10. Kabul kriterleri durumu

| # | Kriter | Durum |
|---|---|---|
| 1 | Apple ID ile giriş, Face ID kilidi | ✅ (Sign in with Apple için Adım 1 gerekli) |
| 2 | Gelir/gider ekleme, düzenleme, silme (onaylı) | ✅ |
| 3 | Hazır kategoriler + kullanıcı kategorileri (ad/ikon/renk) | ✅ |
| 4 | Tarihe göre gruplu işlem listesi | ✅ (gün başlıkları + günlük net) |
| 5 | Dashboard: toplam gelir / gider / bakiye | ✅ |
| 6 | Kategori dağılım grafiği (donut) | ✅ |
| 7 | Haftalık / aylık / yıllık trend + dönem karşılaştırma | ✅ |
| 8 | Offline-first tam fonksiyon | ✅ |
| 9 | Otomatik iCloud (CloudKit) yedekleme | ✅ (Adım 2 sonrası aktif) |
| 10 | Dark Mode | ✅ (sistem/aydınlık/karanlık seçimi) |
| 11 | iPhone'da native, HIG uyumlu görünüm | ✅ |
| 12 | Çoklu para birimi + kur çevrimi | ✅ |
| 13 | Ödeme yöntemi: Çek ve Banka Kartı | ✅ |
| 14 | Nakit dışı yöntemlerde banka seçimi + banka yönetimi | ✅ |
| 15 | Planlı ödemeler + 1 hafta / 1 gün / vade günü hatırlatma | ✅ |
| 16 | Vade bildiriminde Ödedim / Ertele aksiyonları | ✅ |
| 17 | Kategori ve banka listelerinde sıralama ve silme | ✅ |

---

## 11. Kapsam dışı (MVP'de yok)

Fatura fotoğrafı & OCR, **yinelenen (recurring) planlı ödemeler**, bütçe
hedefleri, Excel/PDF dışa aktarma, çoklu kullanıcı paylaşımı, Android, web paneli. Mimari bunların hiçbirine
kapalı değildir — bkz. Bölüm 4 "Genişletilebilirlik".

---

## 12. Gereksinimler

- Xcode 16+
- iOS 17.0+ (SwiftData, Swift Charts, `@Observable`)
- Yalnızca iPhone (portre)
- Swift 5 dil modu
- (Opsiyonel, bulut yedekleme için) Apple Developer Program üyeliği
