import Foundation
import Observation

/// Widget, Kontrol Merkezi, Eylem Düğmesi ve uygulama bağlantısından gelen
/// "yeni kayıt" isteklerini ana sekmeye taşır.
@MainActor
@Observable
final class QuickAddRouter {

    static let shared = QuickAddRouter()

    /// Açılması istenen kayıt ekranı; `MainTabView` gösterip temizler.
    var requestedType: TransactionType?

    @ObservationIgnored private var observer: NSObjectProtocol?

    private init() {
        // Eylem uygulama çalışırken tetiklenirse beklemeden işlenir.
        observer = NotificationCenter.default.addObserver(
            forName: QuickAddRequestStore.didRequestNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in QuickAddRouter.shared.consumePendingRequest() }
        }
    }

    /// `kasaplus://add/expense` gibi bağlantıları işler.
    @discardableResult
    func handle(_ url: URL) -> Bool {
        guard let kind = QuickAddRequestStore.kind(from: url) else { return false }
        request(kind)
        return true
    }

    /// Eylemin App Group'a bıraktığı isteği alır (uygulama öne geldiğinde).
    func consumePendingRequest() {
        if let kind = QuickAddRequestStore.consume() {
            request(kind)
        }
    }

    private func request(_ kind: QuickAddKind) {
        requestedType = kind == .income ? .income : .expense
    }
}
