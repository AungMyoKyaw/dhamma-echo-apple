import AVKit
import DhammaCore
import SwiftUI

#if os(macOS)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

// MARK: - AirPlay Route Picker Wrapper

struct AirPlayRoutePickerView: View {
    var body: some View {
        #if os(iOS)
        AirPlayPickerRepresentable()
            .frame(minWidth: 44, minHeight: 44)
        #else
        AirPlayPickerRepresentable()
            .frame(width: 26, height: 26)
        #endif
    }
}

#if os(macOS)
private struct AirPlayPickerRepresentable: NSViewRepresentable {
    func makeNSView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.isRoutePickerButtonBordered = false
        return picker
    }

    func updateNSView(_ nsView: AVRoutePickerView, context: Context) {}
}
#elseif os(iOS)
private struct AirPlayPickerRepresentable: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.prioritizesVideoDevices = false
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}
#endif

// MARK: - iOS Mini Player Accessory

struct MiniPlayerAccessoryView: View {
    @Bindable var model: AppModel
    @Environment(\.colorScheme) private var colorScheme
    #if os(iOS)
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement
    #endif

    private var isInline: Bool {
        #if os(iOS)
        return placement == .inline
        #else
        return false
        #endif
    }

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)
        let playback = model.playback

        if let talk = playback.currentTalk {
            let progress = playback.duration > 0 ? playback.currentTime / playback.duration : 0
            VStack(spacing: 0) {
                HStack(spacing: isInline ? 8 : 10) {
                    if !isInline, let teacherId = talk.teacherId {
                        TeacherAvatarView(
                            teacherId: teacherId,
                            teacherName: talk.teacherName,
                            size: 36,
                            isFeatured: FeaturedTeachers.isFeatured(teacherId)
                        )
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(talk.displayTitle)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(palette.ink)
                            .lineLimit(1)
                            .myanmarScriptSafeLine()
                        if !isInline {
                            Text(talk.teacherName)
                                .font(.caption2)
                                .foregroundStyle(palette.inkMuted)
                                .lineLimit(1)
                                .myanmarScriptSafeLine()
                        }
                    }
                    Spacer(minLength: 4)

                    Button {
                        playback.togglePlayPause()
                    } label: {
                        Group {
                            if playback.isBuffering {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(palette.lacquer)
                            }
                        }
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(playback.isPlaying ? "Pause" : "Play")

                    if !isInline {
                        Button {
                            playback.skip(by: 15)
                        } label: {
                            Image(systemName: "goforward.15")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(palette.ink)
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Skip forward 15 seconds")
                    }
                }
                .padding(.leading, 14)
                .padding(.trailing, 4)
                .padding(.vertical, isInline ? 2 : 4)

                if !isInline && playback.duration > 0 {
                    BaganProgressTrack(progress: progress, height: 2)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                if talk.isVideo { model.isVideoPresented = true } else { model.isNowPlayingPresented = true }
            }
        }
    }
}
