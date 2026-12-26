import MediaPlayer
import UIKit

/// Lock screen, Control Center, Dynamic Island and headphone buttons.
@MainActor
enum NowPlayingCenter {
    static func configure(player: PlayerController) {
        let center = MPRemoteCommandCenter.shared()
        func bind(_ command: MPRemoteCommand, _ action: @escaping @MainActor (PlayerController, MPRemoteCommandEvent) -> Void) {
            command.isEnabled = true
            command.addTarget { [weak player] event in
                MainActor.assumeIsolated {
                    guard let player, player.current != nil else { return .noSuchContent }
                    action(player, event)
                    return .success
                }
            }
        }
        bind(center.playCommand) { p, _ in p.resume() }
        bind(center.pauseCommand) { p, _ in p.pause() }
        bind(center.togglePlayPauseCommand) { p, _ in p.toggle() }
        bind(center.nextTrackCommand) { p, _ in p.next() }
        bind(center.previousTrackCommand) { p, _ in p.previous() }
        bind(center.changePlaybackPositionCommand) { p, event in
            if let e = event as? MPChangePlaybackPositionCommandEvent { p.seek(to: e.positionTime) }
        }
        bind(center.likeCommand) { p, _ in p.toggleFavorite() }
    }

    static func update(track: Track?, position: Double, duration: Double, rate: Double, playing: Bool) {
        let center = MPNowPlayingInfoCenter.default()
        guard let track else {
            center.nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.displayArtist,
            MPMediaItemPropertyAlbumTitle: track.album,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: position,
            MPNowPlayingInfoPropertyPlaybackRate: playing ? rate : 0,
        ]
        if let id = track.artworkID, let image = ArtworkStore.image(id, pixels: 600) {
            info[MPMediaItemPropertyArtwork] = artwork(image)
        }
        center.nowPlayingInfo = info
        MPRemoteCommandCenter.shared().likeCommand.isActive = track.isFavorite
    }

    /// The system calls the handler off the main thread.
    private nonisolated static func artwork(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }
}
