import SwiftUI

/// Profil avatarı: adın baş harfleri, ad yoksa kişi ikonu.
///
/// Sign in with Apple profil fotoğrafı paylaşmadığı için fotoğraf yerine
/// baş harfler kullanılır.
struct ProfileAvatar: View {
    let name: String?
    var size: CGFloat = 46

    var body: some View {
        ZStack {
            // Uygulama ikonuyla uyumlu grafit zemin
            LinearGradient(
                colors: AppTheme.Brand.graphite,
                startPoint: .top,
                endPoint: .bottom
            )
            if let initials {
                Text(initials)
                    .font(.system(size: size * 0.38, weight: .semibold, design: .rounded))
                    .foregroundStyle(LinearGradient(colors: [.white, Color(white: 0.78)], startPoint: .top, endPoint: .bottom))
            } else {
                Image(systemName: "person.fill")
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        // İkondaki metal kenar gibi ince gümüş çerçeve; koyu temada zeminden ayrışır.
        .overlay(Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: max(1, size / 46)))
        .accessibilityHidden(true)
    }

    private var initials: String? {
        let words = (name ?? "")
            .split(whereSeparator: { $0.isWhitespace })
            .compactMap(\.first)
        guard let first = words.first else { return nil }
        let letters = words.count > 1 ? [first, words[words.count - 1]] : [first]
        return String(letters).uppercased(with: AppLanguage.current.locale)
    }
}
