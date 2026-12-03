import Foundation

public struct SearchEntry: Identifiable, Hashable {
    public enum Kind: String { case application, directory, file, command }
    public let id: String
    public let title: String
    public let subtitle: String
    public let kind: Kind
    public let keywords: [String]
    public init(id: String, title: String, subtitle: String, kind: Kind, keywords: [String] = []) {
        self.id = id; self.title = title; self.subtitle = subtitle; self.kind = kind; self.keywords = keywords
    }
    public func score(for query: String) -> Int? {
        let needle = query.folding(options: [.caseInsensitive,.diacriticInsensitive], locale: .current)
        let name = title.folding(options: [.caseInsensitive,.diacriticInsensitive], locale: .current)
        if needle.isEmpty { return nil }
        if name == needle { return 0 }
        if name.hasPrefix(needle) { return kind == .command ? 1 : 2 }
        if name.contains(needle) || keywords.contains(where: { $0.localizedStandardContains(query) }) { return kind == .command ? 3 : 4 }
        return nil
    }
    public static func ranked(_ entries: [SearchEntry], query: String, limit: Int = 50) -> [SearchEntry] {
        var seen = Set<String>()
        return entries.compactMap { item -> (SearchEntry,Int)? in
            guard seen.insert(item.id).inserted, let score = item.score(for: query) else { return nil }
            return (item,score)
        }.sorted { $0.1 == $1.1 ? $0.0.title.localizedStandardCompare($1.0.title) == .orderedAscending : $0.1 < $1.1 }.prefix(limit).map(\.0)
    }
}
