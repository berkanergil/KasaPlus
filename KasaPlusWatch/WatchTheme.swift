import SwiftUI

/// iPhone uygulamasıyla aynı renkler (Assets'teki IncomeColor/ExpenseColor/AccentColor'ın koyu
/// tema değerleri; Watch her zaman koyu arka plan kullanır). Vurgu rengi ikondaki Wallet mavisidir.
enum WatchTheme {
    static let income = Color(red: 0.243, green: 0.769, blue: 0.478)
    static let expense = Color(red: 0.937, green: 0.353, blue: 0.373)
    static let accent = Color(red: 0.180, green: 0.608, blue: 1.0)
}

extension Color {
    /// "#RRGGBB" biçimindeki kategori rengini çözer.
    init(watchHex hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        self.init(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }
}

enum WatchFormat {
    static func money(_ amount: Double, code: String, showsSign: Bool = false) -> String {
        let style = FloatingPointFormatStyle<Double>.Currency(code: code)
            .precision(.fractionLength(amount.rounded() == amount ? 0 : 2))
        let text = abs(amount).formatted(style)
        guard showsSign, amount != 0 else { return amount < 0 ? "−\(text)" : text }
        return amount > 0 ? "+\(text)" : "−\(text)"
    }
}

/// Kategori ikonu — iPhone'daki rozetin küçük hâli.
struct WatchCategoryIcon: View {
    let iconName: String
    let colorHex: String
    var size: CGFloat = 28

    var body: some View {
        let color = Color(watchHex: colorHex)
        Image(systemName: iconName)
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(color.opacity(0.22), in: Circle())
            .accessibilityHidden(true)
    }
}
