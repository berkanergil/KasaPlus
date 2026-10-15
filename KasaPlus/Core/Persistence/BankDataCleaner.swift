import Foundation
import SwiftData

/// Banka bilgisi artık tutulmuyor (1.5). Eski kayıtlardaki banka bağlantısını ve
/// banka listesini temizler.
///
/// Yalnızca `bankID` alanı boşaltılır ve `Bank` kayıtları silinir; işlemlerin ve
/// planlı ödemelerin tutar, tarih, not, kategori gibi diğer alanlarına — güncellenme
/// zamanı dahil — dokunulmaz. Her açılışta çalışması güvenlidir: temizlenecek bir
/// şey yoksa hiçbir şey yazmaz (eski sürüm kullanan bir cihazdan iCloud ile yeniden
/// gelen banka bilgisi de böylece temizlenir).
enum BankDataCleaner {

    /// - Returns: Veri değiştiyse `true`.
    @discardableResult
    @MainActor
    static func cleanIfNeeded(userID: String, context: ModelContext) -> Bool {
        guard !userID.isEmpty else { return false }
        var changed = false

        let transactions = (try? context.fetch(FetchDescriptor<FinanceTransaction>(
            predicate: #Predicate { $0.userID == userID && $0.bankID != nil }
        ))) ?? []
        for item in transactions {
            item.bankID = nil
            changed = true
        }

        let payments = (try? context.fetch(FetchDescriptor<PlannedPayment>(
            predicate: #Predicate { $0.userID == userID && $0.bankID != nil }
        ))) ?? []
        for item in payments {
            item.bankID = nil
            changed = true
        }

        let banks = (try? context.fetch(FetchDescriptor<Bank>(
            predicate: #Predicate { $0.userID == userID }
        ))) ?? []
        for bank in banks {
            // Nesne bazlı silme: CloudKit silmeyi diğer cihazlara da taşır.
            context.delete(bank)
            changed = true
        }

        if changed {
            try? context.save()
        }
        return changed
    }
}
