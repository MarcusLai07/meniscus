// The media keys and macOS's Now Playing while the page is gone (docs/MUSIC.md §2). With a song
// loaded, WebKit looks after both by itself, under our name. Asleep, or just started, nobody
// would, and Play would go to another app. So this stands in: it shows the remembered song,
// paused, and Play brings it back.

import AppKit
import BarModel
import MediaPlayer

@MainActor
final class MusicKeys {
    var onPlay: () -> Void = {}
    private(set) var isShown = false
    private var shown: (playback: Playback, cover: CGImage?)?
    private var targets: [(MPRemoteCommand, Any)] = []

    func show(_ playback: Playback, cover: CGImage?) {
        guard let song = playback.song else { return stop() }
        if let shown, shown.playback == playback, shown.cover === cover { return }
        shown = (playback, cover)
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: song.title, MPMediaItemPropertyArtist: song.artist,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: playback.position, MPNowPlayingInfoPropertyPlaybackRate: 0.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
        ]
        if song.length > 0 { info[MPMediaItemPropertyPlaybackDuration] = song.length }
        if let cover { info[MPMediaItemPropertyArtwork] = Self.artwork(cover) }
        if !isShown { listen() }
        isShown = true
        let centre = MPNowPlayingInfoCenter.default()
        centre.nowPlayingInfo = info
        centre.playbackState = .paused
    }

    /// The page has the song, so WebKit shows it. macOS gives the keys to whoever played last and
    /// counts WebKit's helper apart from us, so it is told here too when our music plays: otherwise
    /// another app that played before would get Play once the page is gone.
    func step(aside playing: Bool) {
        hide()
        let state = playing ? MPNowPlayingPlaybackState.playing : .paused
        if MPNowPlayingInfoCenter.default().playbackState != state { MPNowPlayingInfoCenter.default().playbackState = state }
    }

    func stop() {
        hide()
        MPNowPlayingInfoCenter.default().playbackState = .stopped
    }

    private func hide() {
        guard isShown else { return }
        isShown = false
        shown = nil
        for (command, target) in targets { command.removeTarget(target) }
        targets = []
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    /// Only Play: there is nothing to skip or move in until the song is back.
    private func listen() {
        let commands = MPRemoteCommandCenter.shared()
        for command in [commands.playCommand, commands.togglePlayPauseCommand] {
            command.isEnabled = true
            targets.append((command, command.addTarget { [weak self] _ in
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.onPlay() } }
                return .success
            }))
        }
        for command in [commands.pauseCommand, commands.nextTrackCommand, commands.previousTrackCommand, commands.changePlaybackPositionCommand] {
            command.isEnabled = false
        }
    }

    /// Asked for on a queue of its own, so it must not belong to the main thread.
    private nonisolated static func artwork(_ cover: CGImage) -> MPMediaItemArtwork {
        let size = CGSize(width: cover.width, height: cover.height)
        return MPMediaItemArtwork(boundsSize: size) { _ in NSImage(cgImage: cover, size: size) }
    }
}
