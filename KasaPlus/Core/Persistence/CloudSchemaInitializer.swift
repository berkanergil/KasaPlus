#if DEBUG
import CoreData
import Foundation
import SwiftData

/// CloudKit **Development** şemasını tüm kayıt türleri ve alanlarıyla oluşturur.
/// Yalnızca Debug derlemesinde ve `-KasaPlusInitCloudSchema` açılış parametresiyle
/// çalışır; kullanıcı verisine dokunmaz (geçici, ayrı bir depo kullanır).
///
/// Kullanım: Xcode ▸ Scheme ▸ Run ▸ Arguments'a `-KasaPlusInitCloudSchema` ekleyip
/// iCloud'a giriş yapılmış bir cihazda bir kez çalıştırın. Ardından CloudKit
/// Console ▸ Development ▸ "Deploy Schema Changes…" ile Production'a gönderin.
enum CloudSchemaInitializer {

    static let launchArgument = "-KasaPlusInitCloudSchema"

    static func runIfRequested() {
        guard ProcessInfo.processInfo.arguments.contains(launchArgument) else { return }

        let models: [any PersistentModel.Type] = [
            FinanceTransaction.self, Category.self, Bank.self,
            PlannedPayment.self, Profile.self, Budget.self,
        ]
        guard let model = NSManagedObjectModel.makeManagedObjectModel(for: models) else {
            print("☁️ CloudKit şeması: model oluşturulamadı")
            return
        }

        let url = URL.temporaryDirectory.appending(path: "KasaPlusSchemaInit.sqlite")
        let description = NSPersistentStoreDescription(url: url)
        description.cloudKitContainerOptions = NSPersistentCloudKitContainerOptions(
            containerIdentifier: CloudSyncMonitor.containerIdentifier
        )
        description.shouldAddStoreAsynchronously = false

        let container = NSPersistentCloudKitContainer(name: "KasaPlusSchemaInit", managedObjectModel: model)
        container.persistentStoreDescriptions = [description]

        var loadError: Error?
        container.loadPersistentStores { _, error in loadError = error }
        if let loadError {
            print("☁️ CloudKit şeması: depo açılamadı — \(loadError)")
            return
        }

        do {
            try container.initializeCloudKitSchema()
            print("☁️ CloudKit şeması oluşturuldu. CloudKit Console ▸ Development ▸ Deploy Schema Changes…")
        } catch {
            print("☁️ CloudKit şeması oluşturulamadı — \(error)")
        }

        // Geçici depo arka planda iCloud ile çalışmayı sürdürür; kapatılırsa çöker.
        // Bu yalnızca geliştirici aracı olduğu için uygulama burada kapanır.
        print("☁️ Uygulama kapanıyor. -KasaPlusInitCloudSchema argümanını kaldırıp yeniden çalıştırın.")
        exit(0)
    }
}
#endif
