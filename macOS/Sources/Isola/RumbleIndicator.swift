import SwiftUI

/// Shows only successful media pulses, never the settings test or mere eligibility.
struct RumbleIndicator: View {
    @ObservedObject private var rumble = ControllerRumble.shared
    let source: String?
    let title: String
    let artist: String
    let playing: Bool
    var body: some View {
        let muted = rumble.isMuted(source: source, title: title, artist: artist)
        if muted || (playing && rumble.isVibrating(source: source, title: title, artist: artist)) {
            Button {
                rumble.muteCurrentSong()
            } label: {
                HStack(spacing: 1) {
                    Image(systemName: "wave.3.left").opacity(muted ? 0 : 1)
                    Image(systemName: "gamecontroller.fill")
                        .overlay {
                            if muted {
                                Rectangle().fill(Color.gray).frame(width: 19, height: 2).rotationEffect(.degrees(-45))
                            }
                        }
                    Image(systemName: "wave.3.right").opacity(muted ? 0 : 1)
                }
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(muted ? Color.gray : Color.mint)
                .animation(.easeOut(duration: 0.2), value: muted)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(muted ? "Resume controller rumble for this song" : "Stop controller rumble for this song")
            .help(muted ? "Click to resume rumble for this song" : "Stop rumble until the song changes")
        }
    }
}
