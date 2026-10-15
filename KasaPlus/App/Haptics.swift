import UIKit

/// Kısa dokunsal geri bildirimler. iOS'ta Ayarlar ▸ Ses ve Dokunuş ▸ Sistem
/// Dokunuşları kapalıysa sistem bunları kendiliğinden susturur.
@MainActor
enum Haptics {

    /// Kayıt eklendi / güncellendi / ödendi.
    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    /// Kayıt silindi.
    static func delete() {
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
    }

    /// Kayıt kaydedilemedi (eksik tutar, kategori…).
    static func error() {
        UINotificationFeedbackGenerator().notificationOccurred(.error)
    }

    /// Açılış animasyonu: logo yerine otururken yumuşak bir vuruş.
    static func launch(intensity: CGFloat = 0.7) {
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: intensity)
    }

    /// Kasa kilidi açıldığında kısa, net bir "tık".
    static func click() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}
