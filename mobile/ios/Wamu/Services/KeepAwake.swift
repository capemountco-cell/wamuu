import AVFoundation

/// Keeps WAMU running in the background by playing silence, so it can keep checking for news
/// without Apple push. iOS lets an app run while it plays audio; this plays a loop of zeros
/// mixed with other audio, so nothing is heard, nothing is shown in Now Playing and music
/// from other apps is not interrupted.
///
/// Costs battery (the audio hardware stays on). On by default; Settings, Background turns it off.
/// It stops when the app is swiped away, and a phone call can end it until WAMU is opened again.
@MainActor
final class KeepAwake {
    static let shared = KeepAwake()

    private(set) var isRunning = false
    private var engine = AVAudioEngine()
    private var player = AVAudioPlayerNode()
    private var observers: [NSObjectProtocol] = []

    private init() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { note in
            let ended = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init(rawValue:)) == .ended
            MainActor.assumeIsolated {
                // A call or another app took the audio; take it back when they are done.
                if ended { KeepAwake.shared.restartIfWanted() }
            }
        })
        observers.append(center.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { KeepAwake.shared.restartIfWanted() }
        })
        observers.append(center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { KeepAwake.shared.rebuildAndRestart() }
        })
    }

    private var wanted = false

    func start() {
        wanted = true
        guard !isRunning else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
            let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
            if engine.attachedNodes.contains(player) == false {
                engine.attach(player)
                engine.connect(player, to: engine.mainMixerNode, format: format)
            }
            // One second of silence, looped.
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44_100) else { return }
            buffer.frameLength = buffer.frameCapacity
            if let samples = buffer.floatChannelData?[0] {
                samples.update(repeating: 0, count: Int(buffer.frameLength))
            }
            engine.prepare()
            try engine.start()
            player.scheduleBuffer(buffer, at: nil, options: .loops)
            player.play()
            isRunning = true
        } catch {
            isRunning = false
        }
    }

    func stop() {
        wanted = false
        guard isRunning else { return }
        player.stop()
        engine.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        isRunning = false
    }

    private func restartIfWanted() {
        guard wanted, !engine.isRunning || !player.isPlaying else { return }
        player.stop()
        engine.stop()
        isRunning = false
        start()
    }

    private func rebuildAndRestart() {
        guard wanted else { return }
        engine = AVAudioEngine()
        player = AVAudioPlayerNode()
        isRunning = false
        start()
    }
}
