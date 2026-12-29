import Foundation

/// What is known about the private photos of a year. Only what the user has passed may leave this Mac.
public struct PrivacyRecord: Codable, Sendable, Equatable {
    /// What this Mac thinks of an item.
    public enum Finding: String, Codable, Sendable {
        case ordinary
        case item
    }

    /// Goes up when other photos are looked for, so that what was found before is looked at again.
    static let currentRule = 2

    private var rule = Self.currentRule
    public var found: [Int: Finding] = [:]
    /// Looked at with the labels only, which find less.
    public var basic: Set<Int> = []
    /// What the user changed on the check page: true hides the item.
    public var choices: [Int: Bool] = [:]
    /// May be sent, because the user has seen the check page and continued.
    public var passed: Set<Int> = []
    /// Stays here for the same reason.
    public var hidden: Set<Int> = []

    public init() {}

    func isChecked(_ id: Int) -> Bool { passed.contains(id) || hidden.contains(id) }

    /// The items that stay on this Mac if the user changes nothing.
    func hiding(_ items: [Item]) -> Set<Int> {
        Set(items.filter { item in
            if let choice = choices[item.id] { return choice }
            if isChecked(item.id) { return hidden.contains(item.id) }
            // Something that was not looked at is never offered for sending.
            return found[item.id] != .ordinary
        }.map(\.id))
    }
}

extension PrivacyRecord {
    /// What the user has decided stays when the rule changes; what this Mac found does not.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        choices = try values.decode([Int: Bool].self, forKey: .choices)
        passed = try values.decode(Set<Int>.self, forKey: .passed)
        hidden = try values.decode(Set<Int>.self, forKey: .hidden)
        guard try values.decodeIfPresent(Int.self, forKey: .rule) == Self.currentRule else { return }
        found = try values.decode([Int: Finding].self, forKey: .found)
        basic = try values.decode(Set<Int>.self, forKey: .basic)
    }
}
