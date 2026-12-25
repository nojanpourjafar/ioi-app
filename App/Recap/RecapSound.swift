import AVFoundation

/// The recap's tune on screen. The ambient category is silenced by the Ring/Silent switch and
/// mixes with other apps' audio, so nobody's music stops:
/// https://developer.apple.com/documentation/avfaudio/avaudiosession/category-swift.struct/ambient
@MainActor
struct RecapSound {
    private let player: AVAudioPlayer

    /// Nil when there is nothing to play, or the category can't be set: the default one would stop music.
    init?(_ script: RecapScript, reduceMotion: Bool) {
        let samples = script.soundtrack(reduceMotion: reduceMotion)
        guard !samples.isEmpty,
              (try? AVAudioSession.sharedInstance().setCategory(.ambient)) != nil,
              let player = try? AVAudioPlayer(data: Data(RecapScript.wav(samples))) else { return nil }
        self.player = player
        player.prepareToPlay()
    }

    /// From `t` seconds into the film; a negative `t` waits that long first.
    func play(from t: Double) {
        player.stop()
        if t >= player.duration { return }
        player.currentTime = max(0, t)
        // Starting in the middle of a note clicks.
        player.volume = t > 0 ? 0 : 1
        if t < 0 {
            player.play(atTime: player.deviceCurrentTime - t)
        } else {
            player.play()
            if t > 0 { player.setVolume(1, fadeDuration: 0.03) }
        }
    }

    func stop() { player.stop() }
}
