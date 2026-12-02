import Foundation

/// What a search typed in settings keeps: the items whose app name contains it, however it is cased, accented or
/// widened. Spaces around it are ignored.
public struct ItemSearch: Equatable, Sendable {
    public let query: String

    public init(_ typed: String) {
        query = typed.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var isActive: Bool { !query.isEmpty }

    public func matches(_ appName: String) -> Bool {
        !isActive || matchedRange(in: appName) != nil
    }

    /// The part of the name to mark; nil without a search or a match.
    public func matchedRange(in appName: String) -> Range<String.Index>? {
        guard isActive else { return nil }
        return appName.range(of: query, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive])
    }
}
