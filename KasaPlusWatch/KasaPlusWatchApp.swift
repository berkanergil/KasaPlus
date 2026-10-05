import SwiftUI

@main
struct KasaPlusWatchApp: App {

    @State private var store = WatchStore.shared

    init() {
        WatchStore.shared.activate()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(store)
                .tint(WatchTheme.accent)
        }
    }
}

struct ContentView: View {

    @Environment(WatchStore.self) private var store

    var body: some View {
        NavigationStack {
            if let snapshot = store.snapshot, snapshot.isSignedIn {
                TabView {
                    SummaryPage(snapshot: snapshot)
                    UpcomingPage(payments: snapshot.activeProfile?.upcoming ?? [])
                    RecentPage(transactions: snapshot.activeProfile?.recent ?? [])
                }
                .tabViewStyle(.verticalPage)
            } else {
                ConnectPhoneView(isSignedOut: store.snapshot?.isSignedIn == false)
            }
        }
    }
}

/// iPhone'dan henüz veri gelmediyse ya da oturum kapalıysa gösterilir.
private struct ConnectPhoneView: View {
    let isSignedOut: Bool

    var body: some View {
        // Küçük saatlerde (40/41 mm) metin sığmayabilir; kaydırılabilir olsun.
        ScrollView {
            VStack(spacing: 10) {
                Image(systemName: "iphone.gen3")
                    .font(.system(size: 34))
                    .foregroundStyle(WatchTheme.accent)
                Group {
                    if isSignedOut {
                        Text("iPhone'da giriş yapın")
                    } else {
                        Text("iPhone'da Kasa+'yı açın")
                    }
                }
                    .font(.headline)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Verileriniz iPhone'dan eşitlenir.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        }
        .navigationTitle("Kasa+")
    }
}
