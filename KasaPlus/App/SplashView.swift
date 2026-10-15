import SwiftUI

/// Açılış animasyonu: ikon katmanlarından kurulur. Zemin yaylanarak gelir,
/// kartlar sırayla kasadan yükselir, kadran kilit açılıyormuş gibi döner,
/// ardından "Kasa+" yazısı belirir.
///
/// Sistem açılış ekranıyla (`LaunchBackground`) aynı zemin rengini kullanır;
/// geçişte titreme olmaz. Animasyon ~1 sn sürer; oturum geri yüklenmesi daha
/// uzun sürerse hazır olana kadar bekler. "Hareketi Azalt" açıksa yalnızca
/// görünür ve kaybolur.
struct SplashView: View {

    /// Oturum geri yüklendi mi? Animasyon bitse de bu `true` olana kadar beklenir.
    let isReady: Bool
    let onFinish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var tileVisible = false
    @State private var cardsRaised = [false, false, false, false]
    @State private var dialAngle: Double = -140
    @State private var markerVisible = false
    @State private var titleVisible = false
    @State private var animationDone = false
    @State private var didFinish = false
    @State private var didStart = false

    private let size: CGFloat = 132

    var body: some View {
        ZStack {
            Color("LaunchBackground")
                .ignoresSafeArea()

            VStack(spacing: 22) {
                logo
                VStack(spacing: 6) {
                    Text("Kasa+")
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                    Text("Gelir ve giderlerin, tek dokunuşta.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .opacity(titleVisible ? 1 : 0)
                .offset(y: titleVisible ? 0 : 10)
            }
            // Tam ortada değil, biraz yukarıda: göz merkezi.
            .offset(y: -24)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Kasa+")
        // Animasyon oturum hazır olunca başlar: açılış sırasında ana iş parçacığı
        // meşgulken başlasaydı kareler çizilmeden "oynayıp" biterdi.
        .task(id: isReady) {
            guard isReady, !didStart else { return }
            didStart = true
            await run()
        }
        // Bitiş kontrolü görünümün güncel değerleriyle yapılır; `run()` içindeki
        // `self` kopyası başlangıçtaki `isReady` değerini taşır.
        .onChange(of: isReady) { _, _ in finishIfPossible() }
        .onChange(of: animationDone) { _, _ in finishIfPossible() }
    }

    // MARK: - Katmanlı logo

    private var logo: some View {
        ZStack {
            layer("SplashBackground")
            // Kartlar kasanın arkasında; aşağıdayken gövdenin içinde gizlidir.
            ForEach(0..<4, id: \.self) { index in
                layer("SplashCard\(index)")
                    .offset(y: cardsRaised[index] ? 0 : size * 0.15)
            }
            layer("SplashSafe")
            layer("SplashDial")
                .rotationEffect(.degrees(dialAngle), anchor: UnitPoint(x: 472.0 / 1024, y: 596.0 / 1024))
            layer("SplashMarker")
                .opacity(markerVisible ? 1 : 0)
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous))
        .shadow(color: .black.opacity(0.25), radius: 18, y: 10)
        .scaleEffect(tileVisible ? 1 : 0.82)
        .opacity(tileVisible ? 1 : 0)
    }

    private func layer(_ name: String) -> some View {
        Image(name)
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
    }

    // MARK: - Zamanlama

    private func run() async {
        if reduceMotion {
            LaunchSound.play()
            Haptics.launch()
            tileVisible = true
            cardsRaised = [true, true, true, true]
            dialAngle = 0
            markerVisible = true
            withAnimation(.easeOut(duration: 0.25)) { titleVisible = true }
            try? await Task.sleep(for: .milliseconds(450))
            complete()
            return
        }

        // İlk karenin çizilmesine fırsat ver.
        try? await Task.sleep(for: .milliseconds(60))
        LaunchSound.play()
        Haptics.launch()
        withAnimation(.spring(response: 0.45, dampingFraction: 0.72)) { tileVisible = true }
        withAnimation(.spring(response: 0.9, dampingFraction: 0.62).delay(0.12)) { dialAngle = 0 }
        for index in 0..<4 {
            withAnimation(.spring(response: 0.42, dampingFraction: 0.68).delay(0.18 + Double(index) * 0.07)) {
                cardsRaised[index] = true
            }
        }
        withAnimation(.easeOut(duration: 0.2).delay(0.62)) { markerVisible = true }
        withAnimation(.easeOut(duration: 0.35).delay(0.5)) { titleVisible = true }

        // Kadran yerine oturup işaret belirdiğinde kilit "tık"ı.
        try? await Task.sleep(for: .milliseconds(620))
        Haptics.click()
        try? await Task.sleep(for: .milliseconds(380))
        complete()
    }

    private func complete() {
        animationDone = true
    }

    private func finishIfPossible() {
        guard animationDone, isReady, !didFinish else { return }
        didFinish = true
        onFinish()
    }
}
