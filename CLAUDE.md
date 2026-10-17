# Kasa+ — proje notları

## ⚠️ SwiftData modeli değişince: CloudKit şemasını Production'a gönder

Veriler SwiftData + CloudKit (`iCloud.com.berkanergil.kasaplus`) ile eşitlenir.
App Store / TestFlight sürümleri CloudKit **Production** ortamını kullanır ve
Production şeması kendiliğinden güncellenmez. Production'da olmayan bir alan ya da
kayıt türü içeren her gönderim `BAD_REQUEST` ile reddedilir. Bu durumda kullanıcıların
**hiçbir kaydı iCloud'a gitmez**.

Ekim 2026'da tam olarak bu yaşandı: şema hiç gönderilmemişti, %55 hata oranı vardı ve
uygulamayı silen kullanıcılar verilerini kaybetti.

**Ne zaman:** `KasaPlus/Core/Models/` altındaki bir `@Model` sınıfına alan eklendiğinde,
alanın adı ya da türü değiştiğinde, ya da `PersistenceController.schema`'ya yeni model
eklendiğinde.

**Nasıl (sürüm yayınlanmadan önce):**
1. Xcode ▸ Scheme ▸ Run ▸ Arguments'a `-KasaPlusInitCloudSchema` ekle.
2. iCloud'a giriş yapılmış **gerçek bir cihazda** Debug ile çalıştır. Konsolda
   `☁️ CloudKit şeması oluşturuldu.` görünür ve uygulama kendini kapatır
   (bkz. `CloudSchemaInitializer.swift`).
3. Argümanı kaldır.
4. CloudKit Console ▸ **Development** ▸ Record Types'ta yeni alanları kontrol et.
5. **Deploy Schema Changes…** ile Production'a gönder.
6. Production ▸ Record Types'taki alan sayılarının Development ile aynı olduğunu doğrula.

Model değiştiren her işin sonunda bu adımları kullanıcıya hatırlat.

### CloudKit kısıtları (modeller için)
- Tüm alanlar opsiyonel ya da varsayılan değerli olmalı; `@Attribute(.unique)` kullanılmaz.
- İlişki yerine düz `UUID` referansları kullanılır.
- Production'a gönderilen alanlar ve kayıt türleri silinemez, yeniden adlandırılamaz.
  Kullanılmayan bir modeli (ör. `Bank`) şemadan çıkarma.

## Diğer
- Arayüz metinleri Türkçe ve İngilizce (`Resources/tr.lproj`, `en.lproj`) yazılır.
- Sürüm numarası ve build yalnızca kullanıcı isteyince değiştirilir; commit de öyle.
