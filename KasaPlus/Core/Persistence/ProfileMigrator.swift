import Foundation
import SwiftData

/// Profil desteğine geçiş. Her oturum açılışında ve uygulama öne geldiğinde
/// çalışır; tekrar tekrar çalışması güvenlidir (idempotent):
///
/// 1. Kullanıcının hiç profili yoksa sabit kimlikli "Kişisel" profil oluşturulur.
///    Profil zaten varsa yenisi eklenmez.
/// 2. iCloud eşitlemesiyle aynı kimlikli profil iki kez gelmişse en eskisi kalır.
///    Kayıtlar kimliğe bağlı olduğu için hiçbir kayıt etkilenmez.
/// 3. Profili olmayan kayıtlar (eski sürüm verisi ya da eski sürüm kullanan başka
///    bir cihazdan iCloud ile gelen kayıtlar) ilk profile atanır. Yalnızca `nil`
///    olanlara dokunulduğu için ikinci çalışmada hiçbir şey değişmez; kayıt
///    oluşturulmaz, çoğaltılmaz ve silinmez.
///
/// `OwnershipMigrator` gibi veriyi yalnızca yeniden etiketler.
enum ProfileMigrator {

    /// - Returns: Veri değiştiyse `true`.
    @discardableResult
    @MainActor
    static func migrateIfNeeded(userID: String, context: ModelContext) -> Bool {
        guard !userID.isEmpty else { return false }
        var changed = false

        // 1–2) Profiller
        let profileDescriptor = FetchDescriptor<Profile>(
            predicate: #Predicate { $0.userID == userID && $0.isRemoved == false },
            sortBy: [SortDescriptor(\.createdAt, order: .forward)]
        )
        let existing = (try? context.fetch(profileDescriptor)) ?? []

        var seen = Set<UUID>()
        var kept: [Profile] = []
        for profile in existing {
            if seen.insert(profile.id).inserted {
                kept.append(profile)
            } else {
                context.delete(profile)
                changed = true
            }
        }

        let profiles = kept
            .sorted { ($0.sortOrder, $0.createdAt) < ($1.sortOrder, $1.createdAt) }
        let fallbackID: UUID
        if let first = profiles.first {
            fallbackID = first.id
        } else {
            let personal = Profile(
                id: Profile.defaultProfileID,
                name: L10n.text("Kişisel"),
                sortOrder: 0,
                isDefault: true,
                userID: userID
            )
            context.insert(personal)
            fallbackID = personal.id
            changed = true
        }

        // 3) Profili olmayan kayıtlar
        let transactionDescriptor = FetchDescriptor<FinanceTransaction>(
            predicate: #Predicate { $0.userID == userID && $0.profileID == nil }
        )
        let plannedDescriptor = FetchDescriptor<PlannedPayment>(
            predicate: #Predicate { $0.userID == userID && $0.profileID == nil }
        )
        let now = Date()
        for item in (try? context.fetch(transactionDescriptor)) ?? [] {
            item.profileID = fallbackID
            item.updatedAt = now
            changed = true
        }
        for item in (try? context.fetch(plannedDescriptor)) ?? [] {
            item.profileID = fallbackID
            item.updatedAt = now
            changed = true
        }

        if changed {
            try? context.save()
        }
        return changed
    }
}
