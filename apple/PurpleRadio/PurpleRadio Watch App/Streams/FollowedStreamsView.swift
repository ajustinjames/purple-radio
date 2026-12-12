import SwiftUI
import WatchKit

struct FollowedStreamsView: View {
    let model: FollowedStreamsModel
    let playback: PlaybackModel
    let onSignOut: () async -> Void
    @State private var confirmingSignOut = false
    @State private var showingPlayer = false
    @State private var refreshID = 0

    var body: some View {
        NavigationStack {
            List {
                if let stream = playback.stream {
                    Button {
                        showingPlayer = true
                    } label: {
                        Label(stream.channelName, systemImage: "waveform")
                    }
                    .accessibilityHint("Show player")
                }
                switch model.state {
                case .loading:
                    ProgressView("Finding channels")
                case .failed:
                    ContentUnavailableView("Couldn’t load channels", systemImage: "wifi.exclamationmark")
                case .loaded(let streams) where streams.isEmpty:
                    ContentUnavailableView("No live channels", systemImage: "antenna.radiowaves.left.and.right.slash")
                case .loaded(let streams):
                    ForEach(streams) { stream in
                        Button {
                            if stream != playback.stream { playback.play(stream) }
                            showingPlayer = true
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(stream.channelName).font(.headline)
                                if !stream.category.isEmpty {
                                    Text(stream.category).font(.caption).foregroundStyle(.secondary)
                                }
                                Text(stream.title).font(.caption2).lineLimit(2)
                            }
                        }
                        .accessibilityHint("Listen live")
                    }
                }
                Button("Refresh", systemImage: "arrow.clockwise") { refreshID += 1 }
                    .disabled(model.refreshing)
                Button("Sign Out", systemImage: "rectangle.portrait.and.arrow.right") {
                    confirmingSignOut = true
                }
            }
            .navigationTitle("Live Now")
            .navigationDestination(isPresented: $showingPlayer) {
                PlayerView(model: playback)
            }
            .confirmationDialog("Sign out of Twitch?", isPresented: $confirmingSignOut) {
                Button("Sign Out", role: .destructive) {
                    Task { await onSignOut() }
                }
            }
        }
        .task(id: refreshID) { await model.refresh() }
    }
}

private struct PlayerView: View {
    let model: PlaybackModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            switch model.state {
            case .idle:
                EmptyView()
            case .connecting:
                ProgressView("Connecting")
            case .playing, .paused:
                NowPlayingView()
            case .ended:
                retry("Stream ended")
            case .failed(let message):
                retry(message)
            }
        }
        .navigationTitle(model.stream?.channelName ?? "Player")
        .onChange(of: model.state) {
            if model.state == .idle { dismiss() }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Stop", systemImage: "stop.fill") {
                    model.stop()
                }
            }
        }
    }

    private func retry(_ message: String) -> some View {
        VStack {
            Text(message)
            Button("Try Again") {
                if let stream = model.stream { model.play(stream) }
            }
        }
    }
}
