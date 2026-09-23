import Foundation

/// Watch uygulaması ile komplikasyon (widget eklentisi) arasında paylaşılan son özet.
/// Her iki hedefte de derlenir; App Group kapsayıcısındaki UserDefaults'u kullanır.
enum SharedSnapshotStore {

    static let appGroup = "group.com.berkanergil.kasaplus"
    private static let key = "watch.snapshot"

    private static var defaults: UserDefaults {
        UserDefaults(suiteName: appGroup) ?? .standard
    }

    static func load() -> WatchSnapshot? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder.watchSync.decode(WatchSnapshot.self, from: data)
    }

    static func save(_ snapshot: WatchSnapshot) {
        guard let data = try? JSONEncoder.watchSync.encode(snapshot) else { return }
        defaults.set(data, forKey: key)
    }
}
