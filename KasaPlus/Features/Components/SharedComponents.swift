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

// MARK: - Dönem özeti

/// Dönem özeti: büyük net tutar, gelir/gider oranı çubuğu ve altında gelir ile gider.
/// İşlemler ve Raporlar ekranlarında aynı görünür.
struct PeriodSummaryCard: View {
    let summary: PeriodSummary
    let currency: Currency
    /// "Gelirin %27,7'si gidere gitti." satırı.
    var showsRatioNote = false

    private var netTint: Color { summary.net >= 0 ? AppTheme.income : AppTheme.expense }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Net")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(Formatters.money(summary.net, currency: currency, showsSign: true))
                    .font(.system(.title, design: .rounded).weight(.bold))
                    .foregroundStyle(netTint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .contentTransition(.numericText())
            }

            ratioBar

            HStack(alignment: .top, spacing: 12) {
                amount(L10n.text("Gelir"), summary.income, tint: AppTheme.income, systemImage: "arrow.down.left")
                amount(L10n.text("Gider"), summary.expense, tint: AppTheme.expense, systemImage: "arrow.up.right")
            }

            if showsRatioNote, let ratio = summary.expenseRatio {
                Text("Gelirin \(Formatters.percent(ratio * 100))'i gidere gitti.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    /// Gelir (yeşil) ve gider (kırmızı) paylarını gösteren ince çubuk.
    private var ratioBar: some View {
        GeometryReader { proxy in
            let total = summary.income + summary.expense
            let incomeShare = total > 0 ? summary.income / total : 0.5
            HStack(spacing: 3) {
                Capsule().fill(AppTheme.income)
                    .frame(width: max(4, (proxy.size.width - 3) * incomeShare))
                Capsule().fill(AppTheme.expense)
            }
            .opacity(total > 0 ? 1 : 0.25)
        }
        .frame(height: 6)
        .animation(.snappy, value: summary.income)
        .animation(.snappy, value: summary.expense)
        .accessibilityHidden(true)
    }

    private func amount(_ title: String, _ value: Double, tint: Color, systemImage: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.caption.weight(.bold))
                .foregroundStyle(tint)
                .frame(width: 26, height: 26)
                .background(tint.opacity(0.15), in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(Formatters.money(value, currency: currency))
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .contentTransition(.numericText())
            }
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

// MARK: - Dönem çubuğu ve filtre çipleri

/// Dönem seçici: üstte Gün · Hafta · Ay · Yıl (· Tümü) sekmeleri, altta oklarla ya
/// da parmakla kaydırarak gezilen dönem başlığı ("‹  Ekim 2026  ›"). Şimdiki
/// dönemden uzaklaşınca "Bugüne dön" düğmesi çıkar.
struct PeriodBar: View {
    @Binding var period: ReportPeriod
    @Binding var offset: Int
    /// `nil`: "Tümü" sekmesi yok.
    var allTime: Binding<Bool>? = nil
    /// Gelecek dönemlere geçilebilsin mi? (ör. planlı ödemeler)
    var allowsFuture = false

    @Namespace private var selection

    private var isAllTime: Bool { allTime?.wrappedValue ?? false }
    private var canGoForward: Bool { allowsFuture || offset < 0 }

    var body: some View {
        VStack(spacing: 0) {
            segments
                .padding(4)
            Divider()
                .padding(.horizontal, 12)
            navigator
                .frame(height: 46)
        }
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .sensoryFeedback(.selection, trigger: offset)
        .sensoryFeedback(.selection, trigger: period)
    }

    // MARK: Sekmeler

    private var segments: some View {
        HStack(spacing: 2) {
            ForEach(ReportPeriod.allCases) { value in
                segment(title: value.shortTitle, isSelected: !isAllTime && period == value) {
                    allTime?.wrappedValue = false
                    if period != value { period = value }
                    offset = 0
                }
            }
            if allTime != nil {
                segment(title: L10n.text("Tümü"), isSelected: isAllTime) {
                    allTime?.wrappedValue = true
                    offset = 0
                }
            }
        }
    }

    private func segment(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.25)) { action() }
        } label: {
            Text(title)
                .font(.subheadline.weight(isSelected ? .semibold : .medium))
                .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .frame(height: 32)
                .background {
                    if isSelected {
                        Capsule()
                            .fill(Color(.tertiarySystemGroupedBackground))
                            .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
                            .matchedGeometryEffect(id: "segment", in: selection)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: Dönem gezgini

    @ViewBuilder
    private var navigator: some View {
        if isAllTime {
            Text("Tüm kayıtlar")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
        } else {
            HStack(spacing: 0) {
                arrow("chevron.left", label: "Önceki dönem") { offset -= 1 }
                Spacer(minLength: 4)
                VStack(spacing: 1) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .contentTransition(.numericText(value: Double(offset)))
                    if offset != 0 {
                        Button {
                            withAnimation(.snappy) { offset = 0 }
                        } label: {
                            Text(period.currentTitle)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(AppTheme.accent)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("Bugüne dön"))
                    }
                }
                Spacer(minLength: 4)
                arrow("chevron.right", label: "Sonraki dönem") { offset += 1 }
                    .disabled(!canGoForward)
                    .opacity(canGoForward ? 1 : 0.3)
            }
            .contentShape(Rectangle())
            // Parmakla sağa/sola kaydırarak dönem değiştir.
            .gesture(
                DragGesture(minimumDistance: 24).onEnded { value in
                    guard abs(value.translation.width) > abs(value.translation.height) else { return }
                    withAnimation(.snappy) {
                        if value.translation.width > 0 {
                            offset -= 1
                        } else if canGoForward {
                            offset += 1
                        }
                    }
                }
            )
        }
    }

    private var title: String {
        PeriodRange.make(period: period, offset: offset).title
    }

    private func arrow(_ systemName: String, label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy) { action() }
        } label: {
            Image(systemName: systemName)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(AppTheme.accent)
                .frame(width: 48, height: 46)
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
