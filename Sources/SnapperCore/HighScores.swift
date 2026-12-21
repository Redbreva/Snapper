import BBCHighScores
import Foundation

public struct SnapperHighScoreEntry: BBCHighScoreRecord {
    public var name: String
    public var score: Int
    public var level: Int

    public init(name: String, score: Int, level: Int = 1) {
        self.name = name
        self.score = score
        self.level = level
    }
}

/// Top-Eight High Score table matching Acornsoft Snapper V1
/// (8 entries, seeded to 1000 displayed points).
public final class SnapperHighScoreStore: @unchecked Sendable {
    public static let maxEntries = 8
    private let store: BBCHighScoreStore<SnapperHighScoreEntry>

    public var entries: [SnapperHighScoreEntry] { store.entries }
    public var highestScore: Int { store.highest }

    public static let defaultEntries: [SnapperHighScoreEntry] = (0..<maxEntries).map { _ in
        SnapperHighScoreEntry(name: "", score: 1000, level: 1)
    }

    public init(fileURL: URL? = SnapperHighScoreStore.defaultURL()) {
        self.store = BBCHighScoreStore(
            fileURL: fileURL,
            maxEntries: Self.maxEntries,
            defaultHighest: 1000,
            seed: Self.defaultEntries,
            prettyPrint: true,
            sort: {
                if $0.score != $1.score { return $0.score > $1.score }
                return $0.level > $1.level
            }
        )
    }

    public static func defaultURL() -> URL {
        BBCHighScoreStore<SnapperHighScoreEntry>.defaultURL(appFolder: "Snapper")
    }

    public func qualifies(score: Int) -> Bool {
        score > 0 && store.qualifies(score)
    }

    @discardableResult
    public func insert(name: String, score: Int, level: Int) -> Int? {
        guard qualifies(score: score) else { return nil }
        let cleaned = BBCHighScoreStore<SnapperHighScoreEntry>.sanitizeName(
            name,
            maxLength: 19,
            fallback: "PLAYER",
            uppercase: false
        )
        return store.insert(SnapperHighScoreEntry(name: cleaned, score: score, level: level))
    }

    public func reload() { store.reload() }
    public func save() { store.save() }
}
