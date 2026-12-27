import SwiftUI

struct OverlayView: View {
    @ObservedObject var state: VoiceState

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if state.showsProblems && state.connection.needsUser && !state.isPlacing {
                Text("Voiceplates: \(state.connection.text)")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 8).fill(.black.opacity(0.6)))
            }
            if let microphone = state.ownMicrophone {
                MicrophoneRow(microphone: microphone).opacity(microphone == .hidden ? 0 : 1)
            }
            ForEach(state.visibleMembers) { SpeakerRow(speaker: $0) }
            if state.showEveryone && !state.isPlacing && state.others.count > VoiceState.maxRows {
                Text(tr("+ %d more", state.others.count - VoiceState.maxRows))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white)
                    .shadow(color: .black, radius: 2)
                    .padding(.leading, 8)
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            if state.isPlacing {
                RoundedRectangle(cornerRadius: 10)
                    .fill(.black.opacity(0.6))
                    .strokeBorder(.white.opacity(0.8), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
            }
        }
        .overlay(alignment: .bottom) {
            if state.isPlacing {
                Text(tr("Drag me into place"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(.bottom, 52) // above the button
            }
        }
        .animation(.easeOut(duration: 0.12), value: state.visibleMembers)
        .animation(.easeOut(duration: 0.12), value: state.ownMicrophone)
    }
}

/// The user themself: a badge without a picture, so it isn't taken for one of the others.
private struct MicrophoneRow: View {
    private static let green = Color(red: 0.13, green: 0.55, blue: 0.27)
    let microphone: Microphone

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: microphone == .muted ? "mic.slash.fill" : "mic.fill")
                .font(.system(size: 14))
                .foregroundStyle(microphone == .muted ? .red : .white)
            if microphone == .speaking {
                Text(tr("You")).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
            }
        }
        .frame(height: 18)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Capsule().fill(microphone == .speaking ? Self.green.opacity(0.9) : .black.opacity(0.6)))
        .opacity(microphone == .idle ? 0.45 : 1)
    }
}

private struct SpeakerRow: View {
    let speaker: Speaker
    @ObservedObject private var avatars = AvatarStore.shared

    var body: some View {
        HStack(spacing: 8) {
            avatar
                .frame(width: 28, height: 28)
                .background(Color(red: 0.35, green: 0.40, blue: 0.95))
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(speaker.isSpeaking ? .green : .clear, lineWidth: 2.5))
            Text(speaker.name)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
            if speaker.isMuted {
                Image(systemName: "mic.slash.fill").font(.system(size: 11)).foregroundStyle(.red)
            }
        }
        .padding(.leading, 4)
        .padding(.trailing, 12)
        .padding(.vertical, 4)
        .background(Capsule().fill(.black.opacity(0.6)))
        .opacity(speaker.isSpeaking ? 1 : 0.55)
        .onAppear { avatars.load(speaker.avatar) }
        .onChange(of: speaker.avatar) { avatars.load(speaker.avatar) }
    }

    @ViewBuilder private var avatar: some View {
        if let image = avatars.image(for: speaker.avatar) {
            Image(nsImage: image).resizable()
        } else {
            Text(speaker.name.prefix(1).uppercased())
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
        }
    }
}
