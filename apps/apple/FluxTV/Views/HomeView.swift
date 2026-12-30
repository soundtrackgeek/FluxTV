#if os(tvOS)
import SwiftUI

/// First tab on Apple TV: unfinished movies, what is on in the favorites, and recent channels.
struct HomeView: View {
    @Environment(AppModel.self) private var app
    @State private var movies: [Channel] = []
    @State private var favorites: [Channel] = []
    @State private var recent: [Channel] = []
    @State private var nowNext: [String: NowNext] = [:]
    @State private var loaded = false

    private var isEmpty: Bool { movies.isEmpty && favorites.isEmpty && recent.isEmpty }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 50) {
                if !movies.isEmpty {
                    row("Continue Watching") {
                        ForEach(movies) { MovieCard(movie: $0, list: movies).frame(width: 220) }
                    }
                }
                if !favorites.isEmpty {
                    row("On Now in Favorites") {
                        ForEach(favorites) { LiveCard(channel: $0, nowNext: guide(for: $0), list: favorites) }
                    }
                }
                if !recent.isEmpty {
                    row("Recently Watched") {
                        ForEach(recent) { LiveCard(channel: $0, nowNext: guide(for: $0), list: recent) }
                    }
                }
            }
            .padding(.vertical, 40)
        }
        .overlay {
            if loaded && isEmpty {
                if app.isRefreshing {
                    ProgressView(app.refreshProgress?.message ?? "Loading channels…")
                } else {
                    ContentUnavailableView(
                        "Nothing Here Yet", systemImage: "house",
                        description: Text("Channels you watch and add to your favorites show up here."))
                }
            }
        }
        // Reload when the player closes: the history and resume points have changed.
        .task(id: "\(app.source?.id ?? 0)|\(app.catalogVersion)|\(app.favoritesVersion)|\(app.player.isPresented)") {
            guard !app.player.isPresented else { return }
            await load()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                guard !Task.isCancelled else { return }
                await loadGuide()
            }
        }
    }

    private func row<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.headline).foregroundStyle(.secondary)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 40) { content() }
            }
            .scrollClipDisabled()
        }
        .focusSection()
    }

    private func guide(for channel: Channel) -> NowNext? {
        channel.epgId.flatMap { nowNext[$0] }
    }

    private func load() async {
        guard let id = app.source?.id else { return }
        let resumeIds = app.unfinishedMovieIds
        let result = try? await app.run { engine in
            (
                // Movies the provider has removed are skipped.
                movies: resumeIds.compactMap { try? engine.channel(sourceId: id, kind: .movie, channelId: $0) },
                favorites: try engine.favorites(sourceId: id, kind: .live),
                recent: try engine.recent(sourceId: id, kind: .live, limit: 20)
            )
        }
        guard !Task.isCancelled else { return }
        movies = result?.movies ?? []
        favorites = result?.favorites ?? []
        recent = result?.recent ?? []
        loaded = true
        await loadGuide()
    }

    private func loadGuide() async {
        guard let id = app.source?.id else { return }
        let rows = await app.nowNext(for: favorites + recent, sourceId: id)
        guard !Task.isCancelled else { return }
        nowNext = rows
    }
}

/// A channel with what is on now.
private struct LiveCard: View {
    let channel: Channel
    let nowNext: NowNext?
    let list: [Channel]
    @Environment(AppModel.self) private var app

    var body: some View {
        Button {
            guard let id = app.source?.id else { return }
            app.player.play(channel, in: list, sourceId: id)
        } label: {
            HStack(spacing: 20) {
                ChannelLogo(channel: channel, size: 100)
                VStack(alignment: .leading, spacing: 6) {
                    Text(channel.displayName).font(.headline).lineLimit(1)
                    NowPlayingLine(nowNext: nowNext)
                }
                Spacer(minLength: 0)
            }
            .padding(20)
            .frame(width: 480, height: 150)
        }
        .buttonStyle(.card)
        .contextMenu { FavoriteButton(channel: channel) }
    }
}
#endif
