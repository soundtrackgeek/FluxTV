import Foundation

/// Where a movie was left.
struct ResumePoint: Codable, Equatable, Sendable {
    var position: Double
    var duration: Double
    var updated: Date

    var progress: Double { duration > 0 ? min(1, max(0, position / duration)) : 0 }

    /// Nil when there is nothing worth resuming: barely started, or watched to the credits.
    init?(position: Double, duration: Double, updated: Date = .now) {
        guard position.isFinite, duration.isFinite, position >= 60, position < duration * 0.95 else { return nil }
        self.position = position
        self.duration = duration
        self.updated = updated
    }
}

/// Resume points per account key and movie id. In user defaults because tvOS may purge the
/// database.
enum ResumeStore {
    typealias Points = [String: [String: ResumePoint]]
    static let limit = 100
    private static let key = "resumePoints"

    static func load() -> Points {
        guard let data = UserDefaults.standard.data(forKey: key) else { return [:] }
        return (try? JSONDecoder().decode(Points.self, from: data)) ?? [:]
    }

    static func save(_ points: Points) {
        guard let data = try? JSONEncoder().encode(points) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    /// Keep the most recent movies only.
    static func trimmed(_ movies: [String: ResumePoint]) -> [String: ResumePoint] {
        guard movies.count > limit else { return movies }
        let newest = movies.sorted { $0.value.updated > $1.value.updated }.prefix(limit)
        return Dictionary(uniqueKeysWithValues: newest.map { ($0.key, $0.value) })
    }
}
