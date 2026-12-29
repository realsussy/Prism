import AVFoundation
import MediaPlayer
import UIKit

@Observable final class Player: NSObject, AVAudioPlayerDelegate {
    var current: Track?
    var playing = false
    var time = 0.0
    var duration = 0.0
    private var queue: [Track] = []
    private var audio: AVAudioPlayer?
    private var url: (Track) -> URL = { _ in URL(fileURLWithPath: "/") }

    override init() {
        super.init()
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [unowned self] _ in resume(); return .success }
        c.pauseCommand.addTarget { [unowned self] _ in pause(); return .success }
        c.nextTrackCommand.addTarget { [unowned self] _ in skip(1); return .success }
        c.previousTrackCommand.addTarget { [unowned self] _ in skip(-1); return .success }
        c.changePlaybackPositionCommand.addTarget { [unowned self] e in
            seek((e as! MPChangePlaybackPositionCommandEvent).positionTime); return .success
        }
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [unowned self] _ in
            if audio?.isPlaying == false { playing = false }
        }
        Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [unowned self] _ in
            if playing { time = audio?.currentTime ?? 0 }
        }
    }

    func play(_ t: Track, in list: [Track], url: @escaping (Track) -> URL) {
        queue = list; self.url = url; start(t)
    }
    private func start(_ t: Track) {
        audio?.stop()
        audio = try? AVAudioPlayer(contentsOf: url(t))
        audio?.delegate = self
        current = t; time = 0; duration = audio?.duration ?? 0
        resume()
    }
    func resume() { try? AVAudioSession.sharedInstance().setActive(true); playing = audio?.play() ?? false; publish() }
    func pause() { audio?.pause(); playing = false; publish() }
    func toggle() { playing ? pause() : resume() }
    func seek(_ s: Double) { audio?.currentTime = s; time = s; publish() }
    func shuffle() { queue.shuffle() }
    func skip(_ step: Int) {
        guard let i = queue.firstIndex(where: { $0.id == current?.id }) else { return }
        start(queue[(i + step + queue.count) % queue.count])
    }
    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) { skip(1) }

    private func publish() {
        guard let t = current else { return }
        var info: [String: Any] = [MPMediaItemPropertyTitle: t.title, MPMediaItemPropertyArtist: t.artist,
            MPMediaItemPropertyPlaybackDuration: duration, MPNowPlayingInfoPropertyElapsedPlaybackTime: audio?.currentTime ?? 0,
            MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0]
        if let d = t.art, let image = UIImage(data: d) {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}
