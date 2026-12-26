import SwiftUI

struct OverlayView: View {
    @ObservedObject var state: VoiceState

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if state.isPlacing {
                Text(tr("Drag me into place, then choose “Keep This Position” in the menu"))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if state.showsProblems && state.connection.needsUser && !state.isPlacing {
                Text("Voiceplates: \(state.connection.text)")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 8).fill(.black.opacity(0.6)))
            }
            ForEach(state.visibleMembers) { SpeakerRow(speaker: $0) }
            if state.showEveryone && state.members.count > VoiceState.maxRows {
                Text(tr("+ %d more", state.members.count - VoiceState.maxRows))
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
                    .fill(.black.opacity(0.45))
                    .strokeBorder(.white.opacity(0.8), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
            }
        }
        .animation(.easeOut(duration: 0.12), value: state.visibleMembers)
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
