import Foundation
import SwiftData

/// SwiftData `ModelContainer`'ını üreten tek nokta.
/// Uygulama offline-first çalıştığı için yerel depo her zaman zorunludur.
enum PersistenceController {
    /// ⚠️ Buradaki modellerde (ya da alanlarında) değişiklik olursa, sürümden önce
    /// CloudKit şeması Production'a gönderilmeli; yoksa iCloud yedeği durur.
    /// Adımlar: CLAUDE.md ▸ "CloudKit şemasını Production'a gönder".
    static let schema = Schema([
        FinanceTransaction.self,
        Category.self,
        Bank.self,
        PlannedPayment.self,
        Profile.self,
        Budget.self
    ])

    /// Diskteki depo hiçbir şekilde açılamadıysa `true`. Uygulama bu durumda boş
    /// bir ekran yerine "verileriniz açılamadı" uyarısı gösterir; böylece veri
    /// kaybolmuş gibi görünmez ve kullanıcı uygulamayı silmeye yönelmez.
    nonisolated(unsafe) private(set) static var didFailToOpenStore = false
    /// Depo iCloud eşitlemesiyle açıldıysa `true` (bkz. `CloudSyncMonitor`).
    nonisolated(unsafe) private(set) static var isCloudSyncEnabled = true

    /// Uygulamanın gerçek (diskte kalıcı) konteyneri.
    static func makeContainer() -> ModelContainer {
        // Depo uygulamanın kendi klasöründe kalmalı. Uygulamada App Group yetkisi
        // (widget'lar için) olduğundan `.automatic` depoyu grup klasörüne taşır ve
        // mevcut kullanıcıların verisi görünmez olurdu.
        let configuration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: false,
            groupContainer: .none,
            cloudKitDatabase: .automatic
        )
        do {
            return try ModelContainer(for: schema, configurations: [configuration])
        } catch {
            // iCloud eşitlemesi kurulamadıysa aynı dosyayı eşitlemesiz aç: kayıtlar
            // görünmeye devam eder, eşitleme bir sonraki açılışta yeniden denenir.
            let localOnly = ModelConfiguration(
                schema: schema,
                isStoredInMemoryOnly: false,
                groupContainer: .none,
                cloudKitDatabase: .none
            )
            if let container = try? ModelContainer(for: schema, configurations: [localOnly]) {
                isCloudSyncEnabled = false
                return container
            }
            // Dosya hiç açılamadı. Diskteki veriye dokunulmaz; bu oturum boş bir
            // bellek içi depoyla açılır ve kullanıcıya uyarı gösterilir (RootView).
            assertionFailure("Kalıcı ModelContainer oluşturulamadı: \(error)")
            didFailToOpenStore = true
            isCloudSyncEnabled = false
            let fallback = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
            do {
                return try ModelContainer(for: schema, configurations: [fallback])
            } catch {
                // Bellek içi depo da kurulamıyorsa şema tanımı bozuktur; bu bir
                // geliştirme hatasıdır ve sessizce devam etmek doğru olmaz.
                fatalError("SwiftData şeması geçersiz: \(error)")
            }
        }
    }

    /// Önizleme ve testler için bellek içi konteyner.
    @MainActor
    static func makePreviewContainer() -> ModelContainer {
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        do {
            let container = try ModelContainer(for: schema, configurations: [configuration])
            DefaultCategories.seedIfNeeded(context: container.mainContext, userID: "preview-user")
            return container
        } catch {
            fatalError("Önizleme konteyneri oluşturulamadı: \(error)")
        }
    }
}
