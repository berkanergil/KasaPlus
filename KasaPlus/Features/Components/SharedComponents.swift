import SwiftUI
import UIKit

// MARK: - Kategori rozeti

struct CategoryIconBadge: View {
    let iconName: String
    let colorHex: String
    var size: CGFloat = 38

    var body: some View {
        let color = Color(hex: colorHex)
        return Image(systemName: iconName)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(color.opacity(0.15), in: RoundedRectangle(cornerRadius: size * 0.29, style: .continuous))
            .accessibilityHidden(true)
    }
}

// MARK: - Kart kabı

struct CardContainer<Content: View>: View {
    var padding: CGFloat = AppTheme.cardPadding
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius, style: .continuous)
                    .fill(Color(.secondarySystemGroupedBackground))
            )
    }
}

// MARK: - iPad / geniş ekran düzeni

/// Kart ekranlarının (Özet, Raporlar) içeriği. Dar ekranda tek sütun;
/// iPad gibi geniş ekranda kartlar iki sütuna yayılır ve toplam genişlik
/// sınırlanır, böylece kartlar ekran boyu uzamaz.
struct AdaptiveCardColumns<Header: View, Leading: View, Trailing: View>: View {

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @ViewBuilder var header: Header
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing

    var body: some View {
        Group {
            if horizontalSizeClass == .regular {
                VStack(spacing: 16) {
                    header
                    HStack(alignment: .top, spacing: 16) {
                        VStack(spacing: 16) { leading }
                        VStack(spacing: 16) { trailing }
                    }
                }
                .padding(24)
                .frame(maxWidth: AppLayout.wideContentWidth)
            } else {
                VStack(spacing: 16) {
                    header
                    leading
                    trailing
                }
                .padding(16)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

enum AppLayout {
    /// Kart ekranlarının geniş ekrandaki azami genişliği.
    static let wideContentWidth: CGFloat = 1100
    /// Liste/form ekranlarının geniş ekrandaki azami genişliği.
    static let readableListWidth: CGFloat = 720
}

extension View {
    /// Liste ve formları geniş ekranda ortalar; satırların iPad'de tüm
    /// genişliğe yayılmasını engeller. Dar ekranda davranış değişmez.
    func readableListWidth(_ maxWidth: CGFloat = AppLayout.readableListWidth) -> some View {
        modifier(ReadableListWidth(maxWidth: maxWidth))
    }
}

private struct ReadableListWidth: ViewModifier {
    let maxWidth: CGFloat
    @State private var containerWidth: CGFloat = 0

    func body(content: Content) -> some View {
        let margin = (containerWidth - maxWidth) / 2
        // Dar ekranda sıfır bile olsa kenar boşluğu vermek, gruplu listenin kendi
        // iç boşluğunu ezer; bu yüzden yalnızca gerçekten gerektiğinde uygulanır.
        Group {
            if margin > 0 {
                content.contentMargins(.horizontal, margin, for: .scrollContent)
            } else {
                content
            }
        }
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear { containerWidth = proxy.size.width }
                    .onChange(of: proxy.size.width) { _, width in containerWidth = width }
            }
        }
    }
}

// MARK: - Sekme ekranı başlığı

/// Sekme ekranlarının üst satırı: solda başlık, sağda ekranın düğmeleri.
/// Büyük başlık ve ayrı araç çubuğu satırı yerine Özet ekranındaki gibi tek
/// satır kullanılır; ekranlar gezinme çubuğunu gizler.
struct ScreenHeader<Actions: View>: View {
    let title: LocalizedStringKey
    /// Liste ekranlarında 10: "İ" gibi harflerin üstü kırpılmasın. Kaydırma
    /// ekranlarında (Raporlar) başlık Varlıklarım ile aynı hizaya gelsin diye daha az.
    var topPadding: CGFloat = 10
    @ViewBuilder var actions: Actions

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Text(title)
                .font(.title2.bold())
                .lineLimit(1)
                // Liste satırı kenarında "A" gibi harflerin sol ayağı kırpılmasın.
                .padding(.leading, 1)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            actions
        }
        .padding(.top, topPadding)
        .padding(.bottom, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension ScreenHeader where Actions == EmptyView {
    init(title: LocalizedStringKey, topPadding: CGFloat = 10) {
        self.init(title: title, topPadding: topPadding) { EmptyView() }
    }
}

/// Başlık satırındaki yuvarlak simge düğmesi (Özet'teki profil düğmesiyle aynı zemin).
/// `isHighlighted` etkin bir durumu (ör. açık filtre) vurgular.
struct HeaderIconLabel: View {
    let systemName: String
    var isHighlighted: Bool = false

    var body: some View {
        Image(systemName: systemName)
            .font(.body.weight(.semibold))
            .foregroundStyle(isHighlighted ? Color.white : AppTheme.accent)
            .frame(width: 38, height: 38)
            .background(
                isHighlighted ? AppTheme.accent : Color(.secondarySystemGroupedBackground),
                in: Circle()
            )
            .contentShape(Circle())
    }
}

/// Gezinme çubuğu gizli ekranlarda `searchable` yerine kullanılan arama alanı.
struct InlineSearchField: View {
    @Binding var text: String
    let prompt: LocalizedStringKey

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField(prompt, text: $text)
                .submitLabel(.search)
                .autocorrectionDisabled()
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Temizle")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color(.tertiarySystemFill), in: Capsule())
    }
}

// MARK: - Paylaşma

/// Sistem paylaşma ekranı (dışa aktarılan dosyalar için).
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// `sheet(item:)` için paylaşılacak dosya.
struct SharedFile: Identifiable {
    let id = UUID()
    let url: URL
}

// MARK: - Özet kutucuğu

struct SummaryTile: View {
    let title: String
    let amount: Double
    let currency: Currency
    let tint: Color
    var systemImage: String?
    var showsSign: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.caption)
                        .foregroundStyle(tint)
                }
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(Formatters.money(amount, currency: currency, showsSign: showsSign))
                .font(.title3.weight(.semibold))
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Boş durum

struct EmptyStateView: View {
    let systemImage: String
    let title: String
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 40))
                .foregroundStyle(.tertiary)
            Text(title)
                .font(.headline)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.borderedProminent)
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
        .padding(.horizontal, 24)
    }
}

// MARK: - Filtre çipleri

/// Tek satırlık dönem seçici: "‹  Ekim 2026 ⌄  ›". Ortadaki menüden gün, hafta,
/// ay, yıl (ve istenirse tüm zamanlar) seçilir; oklar önceki/sonraki döneme geçer.
struct PeriodChip: View {
    @Binding var period: ReportPeriod
    @Binding var offset: Int
    /// `nil`: "Tüm zamanlar" seçeneği yok.
    var allTime: Binding<Bool>? = nil
    /// Gelecek dönemlere geçilebilsin mi? (ör. planlı ödemeler)
    var allowsFuture = false

    private var isAllTime: Bool { allTime?.wrappedValue ?? false }

    var body: some View {
        HStack(spacing: 0) {
            if !isAllTime {
                arrow("chevron.left", label: "Önceki dönem") { offset -= 1 }
            }
            Menu {
                Picker("Dönem", selection: Binding(
                    get: { isAllTime ? nil : period },
                    set: { value in
                        if let value {
                            period = value
                            allTime?.wrappedValue = false
                        } else {
                            allTime?.wrappedValue = true
                        }
                        offset = 0
                    }
                )) {
                    ForEach(ReportPeriod.allCases) { value in
                        Text(value.currentTitle).tag(ReportPeriod?.some(value))
                    }
                    if allTime != nil {
                        Text("Tüm zamanlar").tag(ReportPeriod?.none)
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "calendar")
                        .font(.caption)
                    Text(title)
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.bold))
                }
                .padding(.horizontal, isAllTime ? 12 : 4)
            }
            if !isAllTime {
                arrow("chevron.right", label: "Sonraki dönem") { offset += 1 }
                    .disabled(!allowsFuture && offset >= 0)
            }
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.primary)
        .frame(height: 36)
        .background(Color(.secondarySystemGroupedBackground), in: Capsule())
        .onChange(of: period) { _, _ in offset = 0 }
    }

    private var title: String {
        if isAllTime { return L10n.text("Tüm zamanlar") }
        if offset == 0 { return period.currentTitle }
        return PeriodRange.make(period: period, offset: offset).title
    }

    private func arrow(_ systemName: String, label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.caption.weight(.bold))
                .frame(width: 34, height: 36)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(label)
    }
}

/// Açılır menülü filtre çipi. Etkinken vurgu renginde görünür.
struct FilterChip<Content: View>: View {
    let title: String
    var systemImage: String?
    var isActive = false
    @ViewBuilder var content: Content

    var body: some View {
        Menu {
            content
        } label: {
            FilterChipLabel(title: title, systemImage: systemImage, isActive: isActive, showsChevron: true)
        }
        .menuActionDismissBehavior(.disabled)
    }
}

/// Çip görünümü (menü ya da aç/kapa düğmesi etiketi olarak).
struct FilterChipLabel: View {
    let title: String
    var systemImage: String?
    var isActive = false
    var showsChevron = false

    var body: some View {
        HStack(spacing: 5) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.caption)
            }
            Text(title)
                .lineLimit(1)
            if showsChevron {
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.bold))
            }
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(isActive ? Color.white : Color.primary)
        .padding(.horizontal, 12)
        .frame(height: 36)
        .background(isActive ? AppTheme.accent : Color(.secondarySystemGroupedBackground), in: Capsule())
    }
}

/// Yatay kaydırılan çip satırı.
struct FilterChipRow<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                content
            }
            .padding(.vertical, 2)
        }
        .scrollClipDisabled()
    }
}

// MARK: - Değişim rozeti (▲ %12,4)

struct ChangeBadge: View {
    let change: Double?
    /// Artışın "iyi" sayılıp sayılmayacağı (gelirde iyi, giderde kötü).
    var increaseIsPositive: Bool = true

    var body: some View {
        if let change {
            let isIncrease = change >= 0
            let isGood = isIncrease == increaseIsPositive
            let tint = abs(change) < 0.05 ? Color.secondary : (isGood ? AppTheme.income : AppTheme.expense)

            HStack(spacing: 2) {
                Image(systemName: isIncrease ? "arrow.up.right" : "arrow.down.right")
                    .font(.caption2.weight(.bold))
                Text(Formatters.percent(change))
                    .font(.caption.weight(.semibold))
            }
            .foregroundStyle(tint)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(tint.opacity(0.12), in: Capsule())
            .accessibilityLabel(isIncrease ? "\(Formatters.percent(change)) artış" : "\(Formatters.percent(change)) azalış")
        } else {
            Text("—")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
    }
}

// MARK: - Uyarı şeridi

struct InlineNotice: View {
    let systemImage: String
    let message: String
    var tint: Color = .orange

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: systemImage)
                .font(.caption)
            Text(message)
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(tint)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
