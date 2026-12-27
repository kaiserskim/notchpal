// A stand-in music player: publishes a track and logs the commands it receives.
import AppKit
import MediaPlayer

let log = URL(fileURLWithPath: ProcessInfo.processInfo.environment["PLAYER_LOG"]!)
func write(_ line: String) {
    let handle = try! FileHandle(forWritingTo: log)
    handle.seekToEndOfFile()
    handle.write(Data((line + "\n").utf8))
}
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let art = NSImage(size: NSSize(width: 300, height: 300), flipped: false) { rect in
    NSGradient(starting: .systemPink, ending: .systemOrange)!.draw(in: rect, angle: 45)
    return true
}
let info = MPNowPlayingInfoCenter.default()
var elapsed = 42.0
func publish(playing: Bool) {
    info.nowPlayingInfo = [
        MPMediaItemPropertyTitle: "A Song With Quite a Long Title Indeed", MPMediaItemPropertyArtist: "The Testers",
        MPMediaItemPropertyAlbumTitle: "Album", MPMediaItemPropertyPlaybackDuration: 200.0,
        MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed, MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0,
        MPMediaItemPropertyArtwork: MPMediaItemArtwork(boundsSize: art.size) { _ in art },
    ]
    info.playbackState = playing ? .playing : .paused
}
let center = MPRemoteCommandCenter.shared()
center.playCommand.addTarget { _ in write("play"); publish(playing: true); return .success }
center.pauseCommand.addTarget { _ in write("pause"); publish(playing: false); return .success }
center.togglePlayPauseCommand.addTarget { _ in
    write("toggle"); publish(playing: info.playbackState != .playing); return .success
}
center.nextTrackCommand.addTarget { _ in write("next"); return .success }
center.previousTrackCommand.addTarget { _ in write("previous"); return .success }
center.changePlaybackPositionCommand.addTarget { event in
    elapsed = (event as! MPChangePlaybackPositionCommandEvent).positionTime
    write("seek \(Int(elapsed))"); publish(playing: info.playbackState == .playing); return .success
}
publish(playing: true)
app.run()
