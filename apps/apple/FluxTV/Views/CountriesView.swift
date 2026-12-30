import SwiftUI

enum CountryRoute: Hashable {
    case all
    case country(code: String, name: String)
}

extension Country: Identifiable {
    public var id: String { code }

    /// Flag emoji, for ids that are ISO codes.
    var flag: String? {
        guard code.count == 2 else { return nil }
        return String(String.UnicodeScalarView(code.unicodeScalars.compactMap { UnicodeScalar(0x1F1E6 + $0.value - 65) }))
    }

    /// Every query word must start one of the country's names or codes.
    func matches(_ query: String) -> Bool {
        let text = " " + searchText
        return query.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .lowercased()
            .replacingOccurrences(of: "ø", with: "o")
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .allSatisfy { text.contains(" " + $0) }
    }
}

/// All countries found in the account's categories, favorites first.
struct CountriesView: View {
    @Environment(AppModel.self) private var app
    @State private var countries: [Country] = []
    @State private var loaded = false
    @State private var query = ""

    #if os(tvOS)
    private let columns = [GridItem(.adaptive(minimum: 300, maximum: 400), spacing: 40)]
    private let spacing: CGFloat = 40
    #else
    private let columns = [GridItem(.adaptive(minimum: 150, maximum: 240), spacing: 12)]
    private let spacing: CGFloat = 12
    #endif

    var body: some View {
        let visible = countries.filter { $0.matches(query) }
        let favorites = visible.filter { app.favoriteCountries.contains($0.code) }
        let others = visible.filter { !app.favoriteCountries.contains($0.code) }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: spacing) {
                #if os(tvOS)
                // A plain field opens the keyboard only when selected; `searchable` would keep
                // it on screen above the countries.
                TextField("Search countries", text: $query)
                    .autocorrectionDisabled()
                #endif
                if !favorites.isEmpty {
                    section("Favorites", favorites)
                }
                if !others.isEmpty {
                    section(favorites.isEmpty ? nil : "All Countries", others)
                }
                if loaded && !countries.isEmpty && visible.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
            }
            .padding()
        }
        .navigationTitle("Countries")
        .listFilter(text: $query, prompt: "Search countries")
        .overlay {
            if loaded && countries.isEmpty {
                if app.isRefreshing {
                    ProgressView(app.refreshProgress?.message ?? "Loading channels…")
                } else {
                    ContentUnavailableView(
                        "No Countries", systemImage: "globe",
                        description: Text("None of this account's categories name a country."))
                }
            }
        }
        .task(id: app.catalogVersion) {
            countries = await app.countries()
            loaded = true
        }
    }

    @ViewBuilder
    private func section(_ title: String?, _ items: [Country]) -> some View {
        if let title {
            Text(title).font(.headline).foregroundStyle(.secondary)
        }
        LazyVGrid(columns: columns, spacing: spacing) {
            ForEach(items) { CountryCard(country: $0) }
        }
        #if os(tvOS)
        .focusSection()
        #endif
    }
}

private struct CountryCard: View {
    let country: Country
    @Environment(AppModel.self) private var app

    var body: some View {
        NavigationLink(value: CountryRoute.country(code: country.code, name: country.name)) {
            HStack(spacing: 12) {
                if let flag = country.flag {
                    Text(flag).font(.title)
                } else {
                    Image(systemName: "globe").font(.title)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(country.name).font(.headline).lineLimit(2).minimumScaleFactor(0.8)
                    Text(country.categories.count == 1 ? "1 list" : "\(country.categories.count) lists")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if app.favoriteCountries.contains(country.code) {
                    Image(systemName: "star.fill").font(.caption).foregroundStyle(.yellow)
                }
            }
            #if os(tvOS)
            .padding(20)
            .frame(maxWidth: .infinity, minHeight: 130)
            #else
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 68)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
            #endif
        }
        #if os(tvOS)
        .buttonStyle(.card)
        #else
        .buttonStyle(.plain)
        #endif
        .contextMenu { FavoriteCountryButton(code: country.code) }
    }
}

struct FavoriteCountryButton: View {
    let code: String
    @Environment(AppModel.self) private var app

    var body: some View {
        let isFavorite = app.favoriteCountries.contains(code)
        Button {
            app.toggleFavoriteCountry(code)
        } label: {
            Label(isFavorite ? "Remove from Favorites" : "Add to Favorites", systemImage: isFavorite ? "star.fill" : "star")
        }
    }
}

/// Every live TV and movie category of one country.
struct CountryView: View {
    let code: String
    let name: String
    @Environment(AppModel.self) private var app
    @State private var categories: [Category] = []
    @State private var loaded = false

    var body: some View {
        List {
            #if os(tvOS)
            FavoriteCountryButton(code: code)
            #endif
            section("Live TV", .live)
            section("Movies", .movie)
        }
        .navigationTitle(name)
        #if os(iOS)
        .toolbar { FavoriteCountryButton(code: code) }
        #endif
        .overlay {
            if loaded && categories.isEmpty {
                ContentUnavailableView("No Lists", systemImage: "globe", description: Text("This account has no lists for \(name)."))
            }
        }
        .task(id: app.catalogVersion) {
            categories = await app.countries().first { $0.code == code }?.categories ?? []
            loaded = true
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ kind: ContentKind) -> some View {
        let items = categories.filter { $0.kind == kind }
        if !items.isEmpty {
            Section(title) {
                ForEach(items) { CategoryLink(category: $0) }
            }
        }
    }
}
