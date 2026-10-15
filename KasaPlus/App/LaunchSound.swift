import AVFoundation

/// Açılış animasyonuyla çalan kısa kasa zili.
///
/// `.ambient` ses oturumu kullanılır: sessiz anahtarına uyar ve çalan müziği
/// kesmez, onunla karışır. Ayarlar ▸ Açılış sesi ile kapatılabilir.
@MainActor
enum LaunchSound {

    private static var player: AVAudioPlayer?

    static func play() {
        guard AppSettings.isLaunchSoundEnabled,
              let url = Bundle.main.url(forResource: "LaunchChime", withExtension: "wav")
        else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.ambient, options: [.mixWithOthers])
        try? session.setActive(true)
        player = try? AVAudioPlayer(contentsOf: url)
        player?.volume = 1
        player?.prepareToPlay()
        player?.play()
    }
}
