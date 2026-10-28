import Foundation
import Observation
import UIKit

/// App Store'da daha yeni bir sürüm olup olmadığını denetler.
///
/// iOS uygulamaların kendini güncellemesine izin vermez; yeni sürüm varsa
/// kullanıcıya sorulur ve onay verirse App Store'daki sayfa açılır.
/// Sürüm bilgisi App Store'un herkese açık `lookup` servisinden alınır.
@MainActor
@Observable
final class AppUpdateChecker {

    static let shared = AppUpdateChecker()

    struct Update: Identifiable, Equatable {
        let version: String
        let storeURL: URL
        let releaseNotes: String?
        var id: String { version }
    }

    /// Gösterilecek güncelleme; `nil` ise uyarı yok.
    var availableUpdate: Update?

    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private var isChecking = false

    private enum Keys {
        static let lastCheck = "appUpdate.lastCheck"
        static let postponedVersion = "appUpdate.postponedVersion"
        static let postponedAt = "appUpdate.postponedAt"
        static let trackID = "appUpdate.trackID"
    }

    /// Denetimler arası en az süre.
    private let checkInterval: TimeInterval = 6 * 60 * 60
    /// "Sonra" dendiğinde aynı sürüm için yeniden sormadan önce beklenen süre.
    private let postponeInterval: TimeInterval = 3 * 24 * 60 * 60

    private init() {}

    var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// Açılışta ve uygulama öne geldiğinde çağrılır; sık çağrılması sorun olmaz.
    func checkIfNeeded() {
        #if DEBUG
        if ScreenshotSeeder.isRequested || ScreenshotSeeder.isSignInRequested { return }
        #endif
        guard !isChecking, availableUpdate == nil else { return }
        if let last = defaults.object(forKey: Keys.lastCheck) as? Date,
           Date.now.timeIntervalSince(last) < checkInterval { return }
        isChecking = true
        Task {
            defer { isChecking = false }
            guard let update = await fetchLatest() else { return }
            defaults.set(Date.now, forKey: Keys.lastCheck)
            guard Self.isVersion(update.version, newerThan: currentVersion),
                  !isPostponed(update.version) else { return }
            availableUpdate = update
        }
    }

    enum ManualCheckResult { case upToDate, updateAvailable, failed }

    /// Ayarlar ▸ "Güncellemeleri denetle": bekleme sürelerine bakmadan denetler.
    /// Yeni sürüm varsa uyarı (RootView) gösterilir.
    func checkNow() async -> ManualCheckResult {
        guard let update = await fetchLatest() else { return .failed }
        defaults.set(Date.now, forKey: Keys.lastCheck)
        guard Self.isVersion(update.version, newerThan: currentVersion) else { return .upToDate }
        availableUpdate = update
        return .updateAvailable
    }

    /// App Store'daki değerlendirme sayfası. Uygulama kimliği ilk denetimde saklanır.
    func openReviewPage() async {
        if defaults.integer(forKey: Keys.trackID) == 0 { _ = await fetchLatest() }
        let trackID = defaults.integer(forKey: Keys.trackID)
        guard trackID != 0,
              let url = URL(string: "https://apps.apple.com/app/id\(trackID)?action=write-review") else { return }
        await UIApplication.shared.open(url)
    }

    var buildNumber: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
    }

    /// "Güncelle": App Store'daki sayfayı açar.
    func openStore() {
        guard let update = availableUpdate else { return }
        availableUpdate = nil
        UIApplication.shared.open(update.storeURL)
    }

    /// "Sonra": bu sürüm için bir süre sorulmaz.
    func postpone() {
        guard let update = availableUpdate else { return }
        defaults.set(update.version, forKey: Keys.postponedVersion)
        defaults.set(Date.now, forKey: Keys.postponedAt)
        availableUpdate = nil
    }

    private func isPostponed(_ version: String) -> Bool {
        guard defaults.string(forKey: Keys.postponedVersion) == version,
              let at = defaults.object(forKey: Keys.postponedAt) as? Date else { return false }
        return Date.now.timeIntervalSince(at) < postponeInterval
    }

    // MARK: - App Store

    private struct LookupResponse: Decodable {
        struct Result: Decodable {
            let trackId: Int?
            let version: String
            let trackViewUrl: String
            let minimumOsVersion: String?
            let releaseNotes: String?
        }
        let results: [Result]
    }

    /// Önce cihazın bölgesindeki mağazaya, bulunamazsa varsayılan mağazaya bakılır.
    private func fetchLatest() async -> Update? {
        guard let bundleID = Bundle.main.bundleIdentifier else { return nil }
        var regions: [String?] = [nil]
        if let region = Locale.current.region?.identifier.lowercased() { regions.insert(region, at: 0) }
        for region in regions {
            var components = URLComponents(string: "https://itunes.apple.com/lookup")
            components?.queryItems = [URLQueryItem(name: "bundleId", value: bundleID)]
            if let region { components?.queryItems?.append(URLQueryItem(name: "country", value: region)) }
            guard let url = components?.url else { continue }
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
            request.httpMethod = "GET"
            guard let (data, _) = try? await URLSession.shared.data(for: request),
                  let response = try? JSONDecoder().decode(LookupResponse.self, from: data),
                  let result = response.results.first,
                  let storeURL = URL(string: result.trackViewUrl) else { continue }
            if let trackID = result.trackId { defaults.set(trackID, forKey: Keys.trackID) }
            // Yeni sürüm bu iOS sürümünü desteklemiyorsa sorulmaz.
            if let minimum = result.minimumOsVersion,
               Self.isVersion(minimum, newerThan: UIDevice.current.systemVersion) { return nil }
            return Update(version: result.version, storeURL: storeURL, releaseNotes: result.releaseNotes)
        }
        return nil
    }

    /// "1.10.0" > "1.9.3" gibi sayısal karşılaştırma.
    nonisolated static func isVersion(_ lhs: String, newerThan rhs: String) -> Bool {
        let a = lhs.split(separator: ".").map { Int($0) ?? 0 }
        let b = rhs.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0
            let y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }
}
